"""Read-only commercial-output review; writes new reports, never removes inputs."""
import argparse
import csv
import hashlib
import json
import os
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCOPES = ('commercial-builds', 'commercial-smoke', 'commercial-phase0')
KEEP = 'outputs/commercial-builds/20261212T120531Z/windows'


def scan(folder, errors):
    found = {}
    def onerror(exc):
        errors.append(str(exc))
    for directory, dirs, files in os.walk(folder, followlinks=False, onerror=onerror):
        for name in list(dirs):
            p = Path(directory) / name
            if p.is_symlink() or p.is_junction():
                errors.append(f'Skipped link: {p}')
                dirs.remove(name)
        for name in sorted(files):
            p = Path(directory) / name
            try:
                if p.is_symlink():
                    raise OSError('Skipped file link')
                stat = p.stat()
                found[p.relative_to(folder).as_posix()] = (p, stat.st_size, stat.st_mtime_ns)
            except OSError as exc:
                errors.append(f'{p}: {exc}')
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', required=True)
    args = parser.parse_args()
    dest = (ROOT / args.out).resolve()
    dest.relative_to(ROOT / 'outputs')
    if dest.exists():
        parser.error('Use a new report directory')
    errors, rows, packages = [], [], []
    for scope in SCOPES:
        base = ROOT / 'outputs' / scope
        for rel, (path, size, modified) in scan(base, errors).items():
            parts = rel.split('/')
            package = None
            if scope == 'commercial-builds' and len(parts) > 2 and parts[1] == 'windows':
                package = '/'.join(['outputs', scope, *parts[:2]])
                role = 'retain-verified-release' if package == KEEP else 'older-package-review'
            elif scope == 'commercial-smoke' and len(parts) > 2 and parts[1] == 'player':
                package = '/'.join(['outputs', scope, *parts[:2]])
                role = 'player-copy-review'
            elif scope == 'commercial-builds' and len(parts) > 2 and parts[1] == 'project':
                role = 'staging-snapshot-archive-first'
            elif scope == 'commercial-phase0' and (parts[0] in {'templates', 'windows', 'templates.tpz'}):
                role = 'template-or-early-package-review'
            else:
                role = 'retain-evidence-and-other-files'
            rows.append(dict(path=path.relative_to(ROOT).as_posix(), bytes=size,
                             modified_ns=modified, role=role, package=package or ''))
    # Verify package bytes against original build manifests, not filenames/sizes.
    package_dirs = sorted({row['package'] for row in rows if row['package']})
    for package in package_dirs:
        folder = ROOT / package
        try:
            if '/commercial-smoke/' in package:
                check = json.loads((folder.parent / 'checks.json').read_text())
                release = Path(check['release']).resolve()
                release.relative_to(ROOT / 'outputs/commercial-builds')
            else:
                release = folder
            report = release.parent / 'build-report.json'
            expected = {k.replace('\\', '/'): v for k, v in json.loads(report.read_text())['files'].items()}
            actual = scan(folder, errors)
            missing, extra = sorted(expected.keys() - actual.keys()), sorted(actual.keys() - expected.keys())
            mismatches, digests = [], {}
            for name in sorted(expected.keys() & actual.keys()):
                path, size, modified = actual[name]
                with path.open('rb') as stream:
                    digest = hashlib.file_digest(stream, 'sha256').hexdigest()
                stat = path.stat()
                if (stat.st_size, stat.st_mtime_ns) != (size, modified):
                    raise OSError(f'File changed during hashing: {path}')
                digests[name] = digest
                if digest != expected[name]:
                    mismatches.append(name)
            packages.append(dict(path=package, manifest=report.relative_to(ROOT).as_posix(),
                                 files=len(actual), bytes=sum(v[1] for v in actual.values()),
                                 matches_manifest=not (missing or extra or mismatches),
                                 missing=missing, extra=extra, mismatches=mismatches, sha256=digests))
        except (OSError, ValueError, KeyError) as exc:
            packages.append(dict(path=package, verification_error=str(exc)))
    totals = defaultdict(lambda: dict(files=0, bytes=0))
    groups = defaultdict(lambda: dict(files=0, bytes=0))
    for row in rows:
        for key, table in ((row['role'], totals), ('/'.join(row['path'].split('/')[:3]), groups)):
            table[key]['files'] += 1
            table[key]['bytes'] += row['bytes']
    summary = dict(created_utc=datetime.now(timezone.utc).isoformat(), file_count=len(rows),
                   bytes=sum(r['bytes'] for r in rows), roles=dict(totals),
                   groups=dict(sorted(groups.items())), packages=packages, errors=errors,
                   retain_release=KEEP, deletion_authorized=False,
                   limitations=['Read-only review; no archive or extraction verification.',
                                'Original manifest agreement is not a fresh startup test.',
                                'Staging snapshots may contain unique sources; archive before cleanup.',
                                'All logs, images, evidence and unknown files retained.',
                                'Logical sizes; skipped/read-error paths excluded.'])
    dest.mkdir(parents=True)
    with (dest / 'files.csv').open('w', newline='', encoding='utf-8') as stream:
        writer = csv.DictWriter(stream, fieldnames=['path', 'bytes', 'modified_ns', 'role', 'package'])
        writer.writeheader()
        writer.writerows(sorted(rows, key=lambda row: row['path']))
    (dest / 'review.json').write_text(json.dumps(summary, indent=2), encoding='utf-8')
    print(json.dumps({k: summary[k] for k in ('file_count', 'bytes', 'roles', 'errors')}, indent=2))
    print(json.dumps([dict(path=p['path'], matches_manifest=p.get('matches_manifest'),
                           error=p.get('verification_error')) for p in packages], indent=2))


if __name__ == '__main__':
    main()
