#!/usr/bin/env python3
"""Build once, then move playback between two isolated Sentorr processes."""
import argparse
import json
import os
import shutil
import signal
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

from timing import measure

parser = argparse.ArgumentParser()
parser.add_argument('--media', type=Path, help='Local video at least a minute long; defaults to a looped bundled sample')
parser.add_argument('--show', action='store_true', help='Show both windows and move by hand; nothing is measured')
parser.add_argument('--rounds', type=int, default=5, help='Moves to the TV; it comes back between them')
parser.add_argument('--cold', action='store_true', help='Choose at once, with nothing prepared')
parser.add_argument('--partial', action='store_true', help='Play an unfinished loopback torrent on the phone')
parser.add_argument('--late', action='store_true', help='With --partial: come back once the phone has let go of its torrent')
parser.add_argument('--sidecar', action='store_true', help='Take a chosen subtitle file along')
parser.add_argument('--outage', choices=['brief', 'permanent'], help='Interrupt the phone after the move; requires --partial')
parser.add_argument('--no-build', action='store_true', help='Use the build of the last run')
args = parser.parse_args()
if args.outage and (args.show or not args.partial):
    parser.error('--outage requires --partial and hidden windows')
repo = Path(__file__).resolve().parents[2]
media = args.media.resolve(strict=True) if args.media else None
if not args.no_build:
    subprocess.run(['flutter', 'build', 'macos', '--debug', '-t',
                    'tool/move_lab/main.dart'], cwd=repo, check=True)
executable = repo / 'build/macos/Build/Products/Debug/Sentorr.app/Contents/MacOS/Sentorr'
# The app sandbox's temp folder, which both processes can reach.
base = Path.home() / 'Library/Containers/com.sentorr.sentorr/Data/tmp'
base.mkdir(parents=True, exist_ok=True)
root = Path(tempfile.mkdtemp(prefix='move-lab-', dir=base))
root.chmod(0o700)
fixture = root / f'fixture{media.suffix if media else ".mp4"}'
if media:
    shutil.copy2(media, fixture)
else:
    ffmpeg = shutil.which('ffmpeg')
    if not ffmpeg:
        parser.error('Install ffmpeg or provide --media /path/to/video.mp4')
    seconds = 600 if args.partial else 180
    subprocess.run([ffmpeg, '-hide_banner', '-loglevel', 'error', '-stream_loop', str(seconds // 10),
                    '-i', str(repo / 'tool/codec_lab/assets/media/bbb_h264.mp4'),
                    '-t', str(seconds), '-c', 'copy', str(fixture)], check=True)
print(f'Lab data and logs: {root}', flush=True)
flag = lambda on: '1' if on else '0'
processes = []
failed = False
try:
    for role in ['Phone', 'TV']:
        env = dict(os.environ, SENTORR_LAB_ROLE=role, SENTORR_LAB_ROOT=str(root), SENTORR_LAB_MEDIA=str(fixture),
                   SENTORR_LAB_SHOWN=flag(args.show), SENTORR_LAB_ROUNDS=str(1 if args.outage or args.sidecar else args.rounds),
                   SENTORR_LAB_COLD=flag(args.cold), SENTORR_LAB_PARTIAL=flag(args.partial),
                   SENTORR_LAB_LATE=flag(args.late), SENTORR_LAB_SIDECAR=flag(args.sidecar), SENTORR_LAB_OUTAGE=args.outage or '')
        with (root / f'{role}.log').open('w') as log:
            processes.append(subprocess.Popen([str(executable)], env=env, stdout=log, stderr=subprocess.STDOUT))
    phone, tv = processes
    if args.show:
        print('Two windows are paired. Use the devices button in the player. Ctrl-C closes both.', flush=True)
        for process in processes:
            process.wait()
        raise SystemExit
    deadline = time.monotonic() + 300
    resume_at = None
    interrupted = False
    while any(p.poll() is None for p in processes) and time.monotonic() < deadline:
        if args.outage and not interrupted and (root / 'outage-ready').exists():
            interrupted = True
            if args.outage == 'brief':
                phone.send_signal(signal.SIGSTOP)
                resume_at = time.monotonic() + 3
            else:
                phone.kill()
            (root / 'outage-started').write_text('started')
        if resume_at is not None and time.monotonic() >= resume_at:
            phone.send_signal(signal.SIGCONT)
            resume_at = None
        time.sleep(0.25)
    results = {}
    for role in ['Phone', 'TV']:
        output = root / f'{role}-result.json'
        gone = role == 'Phone' and args.outage == 'permanent'
        results[role] = json.loads(output.read_text()) if output.exists() else {'ok': gone, 'error': 'No result; read its log'}
        if not results[role]['ok']:
            failed = True
            print(role, results[role].get('error'), results[role].get('stack', ''))
    if args.outage and results['TV']['ok']:
        print(json.dumps({k: v for k, v in results['TV'].items() if k != 'frames'}, indent=2))
    elif not failed:
        moves = measure(results)
        for m in moves:
            print(f"to {m['to']:5}  tap to picture {m['tap']:5.0f} ms   gap {m['gap']:5.0f} ms   position {m['jump']:+5.0f} ms")
        for to in ['TV', 'Phone']:
            those = [m for m in moves if m['to'] == to]
            if those:
                print(f"to {to:5}  median tap {statistics.median(m['tap'] for m in those):.0f} ms, "
                      f"median gap {statistics.median(m['gap'] for m in those):.0f} ms, n={len(those)}")
        # Both at once, or a part of the film lost.
        failed = any(m['gap'] < 0 or abs(m['jump']) > 1500 for m in moves)
except KeyboardInterrupt:
    pass
finally:
    for process in processes:
        if process.poll() is None:
            process.send_signal(signal.SIGCONT)
            process.terminate()
    for process in processes:
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
raise SystemExit(1 if failed else 0)
