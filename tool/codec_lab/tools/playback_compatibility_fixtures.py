"""Generate the synthetic cropped video patterns used by Sentorr's local test.

The same bytes are copied into the independent Codec Lab so the test corpus can
be played on every platform even without building the full application.
"""
import json
import shutil
import subprocess
from pathlib import Path

LAB = Path(__file__).resolve().parents[1]
APP_MEDIA = LAB.parents[1] / 'assets' / 'playback_compatibility'
LAB_MEDIA = LAB / 'assets' / 'media'

# Solid red, green, blue, yellow, white and black across the top quarter,
# over a moving pattern. The application samples their centers when mpv
# supports screenshots, and displays a reference for human verification.
BARS = ','.join(
    f'drawbox=x={i * 320}:y=0:w=320:h=200:color={color}:t=fill'
    for i, color in enumerate(('red', 'lime', 'blue', 'yellow', 'white', 'black'))
)
CASES = (
    ('compat_h264.mp4', 'Cropped H.264 · 8-bit', 'libx264', 'yuv420p'),
    ('compat_hevc.mp4', 'Cropped HEVC · 8-bit', 'libx265', 'yuv420p'),
    ('compat_hevc10.mp4', 'Cropped HEVC · 10-bit', 'libx265', 'yuv420p10le'),
    # Most AV1 releases are 10-bit, which AV1 decoders must support anyway.
    ('compat_av1.mp4', 'Cropped AV1 · 10-bit', 'libsvtav1', 'yuv420p10le'),
    ('compat_vp9.webm', 'Cropped VP9 · 8-bit', 'libvpx-vp9', 'yuv420p'),
)

SPEED = {
    'libx264': ('-preset', 'veryfast', '-crf', '32'),
    'libx265': ('-preset', 'ultrafast', '-crf', '32'),
    'libsvtav1': ('-preset', '8', '-crf', '58'),
    'libvpx-vp9': ('-deadline', 'realtime', '-cpu-used', '8', '-row-mt', '1',
                   '-crf', '58', '-b:v', '0'),
}


def generate():
    APP_MEDIA.mkdir(parents=True, exist_ok=True)
    LAB_MEDIA.mkdir(parents=True, exist_ok=True)
    entries = []
    for filename, title, codec, pixels in CASES:
        target = APP_MEDIA / filename
        if not target.exists():
            subprocess.run([
                'ffmpeg', '-hide_banner', '-loglevel', 'error', '-y',
                '-f', 'lavfi', '-i', 'testsrc2=size=1920x804:rate=30',
                '-vf', BARS, '-t', '4', '-an', '-c:v', codec,
                *SPEED[codec], '-pix_fmt', pixels,
                '-movflags', '+faststart', str(target),
            ], check=True)
        copy = LAB_MEDIA / filename
        if not copy.exists() or target.read_bytes() != copy.read_bytes():
            shutil.copyfile(target, copy)
        info = json.loads(subprocess.check_output([
            'ffprobe', '-v', 'error', '-show_streams', '-show_format',
            '-of', 'json', str(target),
        ]))
        entries.append(dict(
            file=filename, title=title,
            purpose='1920×804 moving test pattern with six known color bars. '
                    'Check cropping, chroma corruption and smooth playback.',
            source='Synthetic FFmpeg testsrc2 and solid color bars; '
                   'tools/playback_compatibility_fixtures.py',
            streams=info['streams'], duration=info['format']['duration'],
            bytes=target.stat().st_size,
        ))
    return entries


def _each(pixel):
    return f"format=gbrp,geq=r='{pixel}':g='{pixel}':b='{pixel}',format=rgb24"


# How a working and a failing decoder show the clips, for the test dialog.
EXAMPLES = {
    'example_good.png': 'null',
    'example_colors.png': 'format=yuv444p,swapuv,format=rgb24',
    'example_stripes.png': _each(
        r'p(mod(X+gt(mod(floor(Y/6)\,3)\,0)*mod(floor(Y/6)*97\,150)\,W)\,'
        r'max(0\,Y-mod(floor(X/24)*floor(Y/12)*7\,26)))'),
    'example_green.png':
        r"format=gbrp,geq=r='if(lt(Y\,60)\,p(X\,Y)\,0)':"
        r"g='if(lt(Y\,60)\,p(X\,Y)\,135)':b='if(lt(Y\,60)\,p(X\,Y)\,0)',"
        'format=rgb24',
}


def generate_examples():
    for filename, effect in EXAMPLES.items():
        subprocess.run([
            'ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-y',
            '-ss', '1.5', '-i', str(APP_MEDIA / 'compat_h264.mp4'),
            '-frames:v', '1', '-vf', f'scale=480:202,{effect}',
            str(APP_MEDIA / filename),
        ], check=True)


if __name__ == '__main__':
    manifest = LAB / 'assets' / 'samples.json'
    additions = generate()
    generate_examples()
    entries = json.loads(manifest.read_text()) if manifest.exists() else []
    names = {entry['file'] for entry in additions}
    entries = [entry for entry in entries if entry['file'] not in names]
    manifest.write_text(json.dumps(entries + additions, indent=2), encoding='utf-8')
