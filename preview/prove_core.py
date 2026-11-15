#!/usr/bin/env python3
"""Prove sxos's portable units and host generic instances, not vendor bodies.

Dependencies still participate in contract/flow metadata generation. In
particular, --no-subprojects would omit termination metadata for Inflate.
Top-level generic templates are checked through their host instances, as
required by GNATprove; selecting a template directly only emits a warning.
"""
import argparse
import pathlib
import re
import subprocess
import sys

preview = pathlib.Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--subdirs', default='spark-core', help='isolated proof object directory')
parser.add_argument('-j', type=int, default=8, help='parallel prover jobs')
parser.add_argument('--list-units', action='store_true', help='print the exact unit selection')
args = parser.parse_args()
if args.j < 1:
    parser.error('-j must be positive')

files = [path for directory in (preview.parent / 'src' / 'core', preview)
         for path in directory.iterdir() if path.suffix in ('.adb', '.ads')]
bodies = {path.stem for path in files if path.suffix == '.adb'}
generics = set()
for path in files:
    if path.suffix == '.ads':
        # Classify the outer unit, not a nested generic inside a package.
        declaration = re.search(r'^\s*(generic|package|procedure|function)\b',
                                path.read_text(), re.MULTILINE | re.IGNORECASE)
        if declaration and declaration.group(1).lower() == 'generic':
            generics.add(path.stem)
units = sorted({path.name for path in files if path.stem not in generics
                and (path.suffix == '.adb' or path.stem not in bodies)})
if args.list_units:
    print('\n'.join(units))
    sys.exit(0)
print(f'Selected {len(units)} sxos units, using instances instead of '
      f'{len(generics)} generic templates. SPARK portions are proved; '
      'vendor bodies are not proof targets.', flush=True)
sys.exit(subprocess.run([
    'gnatprove', '-P', str(preview / 'preview.gpr'),
    '--subdirs=' + args.subdirs, '--level=2', '-j' + str(args.j),
    '--checks-as-errors=on', '--warnings=error', '-u', *units,
], cwd=preview.parent).returncode)
