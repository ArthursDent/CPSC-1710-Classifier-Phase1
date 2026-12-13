"""Record package versions without importing packages or reading credentials."""
import importlib.metadata
import json
import platform
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'outputs/preservation-drive-20261213-v2/python-environment.json'
if OUT.exists():
    raise SystemExit('Environment report already exists; refusing to overwrite')
packages = sorted([dict(name=dist.metadata['Name'], version=dist.version)
                   for dist in importlib.metadata.distributions()], key=lambda row: row['name'].lower())
report = dict(python=sys.version, platform=platform.platform(), packages=packages,
    limitations=['Installed project Python environment only; output-local environments are separately archived.',
                 'Version inventory is not proof that every native dependency is portable.',
                 'Archive restoration itself uses Python 3 standard-library modules only.'])
OUT.write_text(json.dumps(report, indent=2), encoding='utf-8')
print(json.dumps(dict(report=str(OUT), package_count=len(packages), python=platform.python_version())))
