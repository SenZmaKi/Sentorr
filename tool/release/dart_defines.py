"""Write a release build's --dart-define-from-file, refusing missing values.

Features hide themselves without their key, so a lost secret would otherwise
ship a release that quietly lacks them.
"""
import json
import os
import sys
from pathlib import Path

NAMES = ('UPDATE_CHANNEL', 'GOOGLE_DRIVE_CLIENT_ID', 'GOOGLE_DRIVE_CLIENT_SECRET',
         'DISCORD_CLIENT_ID', 'TMDB_READ_ACCESS_TOKEN')

if __name__ == '__main__':
    missing = [name for name in NAMES if not os.environ.get(name)]
    if missing:
        raise SystemExit(f"Missing build settings: {', '.join(missing)}")
    Path(sys.argv[1]).write_text(json.dumps({name: os.environ[name] for name in NAMES}))
