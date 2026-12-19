#!/usr/bin/env python3
"""Audit a staged Nimbus.pak and its metadata parity with pakrat.json."""
import json
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
pak = Path(sys.argv[1])

assert pak.is_dir(), f'missing pak dir: {pak}'
assert not any(p.is_symlink() for p in pak.rglob('*')), 'Packages must be FAT32 safe'
for rel in ('launch.sh', 'pak.json', 'bin/nimbus', 'res/icon.png'):
    assert (pak / rel).is_file(), f'missing required file: {rel}'
for rel in ('launch.sh', 'bin/nimbus'):
    assert (pak / rel).stat().st_mode & 0o111, f'not executable: {rel}'
subprocess.run(['sh', '-n', str(pak / 'launch.sh')], check=True)

manifest = json.loads((pak / 'pak.json').read_text())
platform = manifest['platform']
packages = json.loads((root / 'pakrat.json').read_text())['leaf']['packages']
matches = [entry for entry in packages if entry['platform'] == platform]
assert len(matches) == 1, f'Expected one pakrat.json package for {platform}, found {len(matches)}'
store = matches[0]
assert manifest['pak_version'] == store['version']
assert manifest['icon'] == 'res/icon.png'

launcher = (pak / 'launch.sh').read_text()
if platform == 'mlp1':
    assert launcher == (root / 'launch.sh').read_text()
    assert manifest == json.loads((root / 'pak.json').read_text())
else:
    assert platform in ('mlp1-xylem', 'rgdsplus-xylem'), platform
    assert '@PLATFORM@' not in launcher
    board = platform.removesuffix('-xylem')
    assert f'PLATFORM="${{PLATFORM:-{board}}}"' in launcher
    assert 'WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"' in launcher
    assert 'XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/xylem/xdg}"' in launcher
    assert '/etc/ssl/certs/ca-certificates.crt' in launcher

print(f'PASS: {platform}: package layout, FAT32 safety, launcher syntax, metadata parity')
