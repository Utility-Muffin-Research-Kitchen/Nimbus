#!/usr/bin/env python3
"""Offline checks for Nimbus scripts, version parity, pakrat.json, and xylem staging."""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parent.parent

for rel in ('launch.sh', 'scripts/launch-xylem.sh'):
    subprocess.run(['sh', '-n', str(root / rel)], check=True)
subprocess.run(['bash', '-n', str(root / 'scripts/build-mlp1.sh')], check=True)

pak = json.loads((root / 'pak.json').read_text())
pak_version = pak['pak_version']
src_match = re.search(r'#define\s+NIMBUS_VERSION\s+"([^"]+)"', (root / 'src/main.c').read_text())
assert src_match and src_match.group(1) == pak_version, (pak_version, src_match)

pakrat = json.loads((root / 'pakrat.json').read_text())
packages = pakrat['leaf']['packages']
assert [p['platform'] for p in packages] == ['mlp1', 'mlp1-xylem', 'rgdsplus-xylem']
assert {p['version'] for p in packages} == {pak_version}
for pkg in packages:
    plat = pkg['platform']
    assert pkg['artifact_name'] == f'Nimbus.{plat}.pak.zip'
    assert pkg['install_name'] == 'Nimbus.pak'
    assert pkg['package_dir'] == f'build/{plat}/package/Nimbus.pak'

with tempfile.TemporaryDirectory(prefix='nimbus-check-') as tmp:
    work = Path(tmp)
    stub = work / 'nimbus'
    stub.write_text('#!/bin/sh\nexit 0\n')
    stub.chmod(0o755)
    for platform in ('mlp1-xylem', 'rgdsplus-xylem'):
        staged = work / platform / 'Nimbus.pak'
        subprocess.run([sys.executable, str(root / 'scripts/stage-xylem.py'),
                        platform, str(stub), str(staged)], check=True)
        subprocess.run([sys.executable, str(root / 'scripts/check-package.py'),
                        str(staged)], check=True)

print(f'PASS: versions ({pak_version}), shell syntax, pakrat.json, xylem staging and package checks')
