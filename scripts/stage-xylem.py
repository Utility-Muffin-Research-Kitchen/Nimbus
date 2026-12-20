#!/usr/bin/env python3
"""Stage a xylem Nimbus.pak with stamped platform metadata and launcher."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
platform, binary, out_dir = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
assert platform in ('mlp1-xylem', 'rgdsplus-xylem'), f'unsupported xylem platform: {platform}'

if out_dir.exists():
    shutil.rmtree(out_dir)
(out_dir / 'bin').mkdir(parents=True)

shutil.copy2(binary, out_dir / 'bin/nimbus')
(out_dir / 'bin/nimbus').chmod(0o755)

license_file = root / 'LICENSE'
if license_file.is_file():
    shutil.copy2(license_file, out_dir / 'LICENSE')

res_dir = root / 'res'
if res_dir.is_dir():
    shutil.copytree(res_dir, out_dir / 'res', ignore=shutil.ignore_patterns('.DS_Store'))

manifest = json.loads((root / 'pak.json').read_text())
manifest['platform'] = platform
(out_dir / 'pak.json').write_text(json.dumps(manifest, indent=2) + '\n')

template = (root / 'scripts/launch-xylem.sh').read_text()
assert '@PLATFORM@' in template, 'missing @PLATFORM@ placeholder in scripts/launch-xylem.sh'
launcher = out_dir / 'launch.sh'
# Leaf names its folders after the board, without -xylem
launcher.write_text(template.replace('@PLATFORM@', platform.removesuffix('-xylem')))
launcher.chmod(0o755)
subprocess.run(['sh', '-n', str(launcher)], check=True)
