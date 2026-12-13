"""Read-only cleanup inventory. Never follows links, moves, or deletes inputs."""
import argparse
import csv
import hashlib
import json
import os
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCOPES = ('outputs', 'output', 'data', 'experiments', 'tools', 'planning',
          'art_source', 'assets/commander_networks')
VISUAL = {'.png', '.jpg', '.jpeg', '.webp', '.svg', '.pdf', '.mp4', '.mov',
          '.gif', '.pptx', '.blend', '.glb', '.gltf', '.fbx', '.exr', '.wav', '.ogg'}
SOURCE = {'.py', '.gd', '.cs', '.ipynb', '.mjs', '.js', '.ps1', '.sh', '.r'}
MODELS = {'.pt', '.pth', '.ckpt', '.onnx', '.safetensors', '.npz', '.npy', '.pkl', '.joblib'}


def category(rel):
    parts = rel.lower().split('/')
    suffix = Path(rel).suffix.lower()
    if any(p in {'venv', '.venv', 'node_modules', 'site-packages'} for p in parts):
        return 'dependency-review'  # Live research still uses an outputs/ venv.
    if '__pycache__' in parts or suffix in {'.pyc', '.pyo'}:
        return 'cache-candidate'
    if parts[0] in {'data', 'experiments'} or 'freeze' in rel.lower() or 'budget' in rel.lower():
        return 'preserve-research'
    if suffix in SOURCE:
        return 'preserve-source'
    if suffix in VISUAL or parts[0] == 'art_source':
        return 'preserve-visual-or-art'
    if suffix in MODELS or rel.startswith('assets/commander_networks/'):
        return 'preserve-model-or-tensor'
    if parts[0] in {'tools', 'planning'}:
        return 'preserve-source-and-context'
    return 'review-before-cleanup'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', required=True, help='New report directory under outputs/')
    args = parser.parse_args()
    dest = (ROOT / args.out).resolve()
    dest.relative_to((ROOT / 'outputs').resolve())
    if dest.exists():
        parser.error('Report destination already exists; use a fresh directory.')
    rows, errors, links = [], [], []
    for scope in SCOPES:
        start = ROOT / scope
        if not start.exists():
            continue
        def onerror(exc):
            errors.append(str(exc))
        for directory, dirs, files in os.walk(start, followlinks=False, onerror=onerror):
            for name in list(dirs):
                p = Path(directory) / name
                if p.is_symlink() or p.is_junction():
                    links.append(p.relative_to(ROOT).as_posix())
                    dirs.remove(name)
            for name in sorted(files):
                p = Path(directory) / name
                rel = p.relative_to(ROOT).as_posix()
                try:
                    if p.is_symlink():
                        links.append(rel)
                        continue
                    stat = p.stat()
                    kind = category(rel)
                    # Capture original project source; do not hash third-party environments.
                    digest = hashlib.sha256(p.read_bytes()).hexdigest() if (
                        p.suffix.lower() in SOURCE and kind != 'dependency-review') else ''
                    rows.append(dict(path=rel, bytes=stat.st_size,
                                     modified_ns=stat.st_mtime_ns, category=kind, sha256=digest))
                except OSError as exc:
                    errors.append(f'{rel}: {exc}')
    rows.sort(key=lambda r: r['path'])
    totals = defaultdict(lambda: Counter(files=0, bytes=0))
    folders = defaultdict(lambda: Counter(files=0, bytes=0))
    for row in rows:
        totals[row['category']].update(files=1, bytes=row['bytes'])
        parts = row['path'].split('/')
        key = '/'.join(parts[:2]) if parts[0] in {'outputs', 'output'} else parts[0]
        folders[key].update(files=1, bytes=row['bytes'])
    summary = dict(created_utc=datetime.now(timezone.utc).isoformat(), scopes=SCOPES,
                   file_count=len(rows), bytes=sum(r['bytes'] for r in rows),
                   categories=dict(totals),
                   folders=dict(sorted(folders.items(), key=lambda item: -item[1]['bytes'])),
                   skipped_links=sorted(links), errors=errors,
                   limitations=['Logical file sizes, not physical disk allocation.',
                                'Only project source hashed; data/archive integrity not yet verified.',
                                'Point-in-time scan; active files can change. No deletion authorized.',
                                'Dependencies require runtime/reference review before removal.',
                                'Unclassified artifacts require review; no whole folder deletion inferred.'])
    dest.mkdir(parents=True)
    with (dest / 'files.csv').open('w', newline='', encoding='utf-8') as handle:
        writer = csv.DictWriter(handle, fieldnames=['path', 'bytes', 'modified_ns', 'category', 'sha256'])
        writer.writeheader()
        writer.writerows(rows)
    (dest / 'summary.json').write_text(json.dumps(summary, indent=2), encoding='utf-8')
    print(json.dumps(dict(file_count=summary['file_count'], bytes=summary['bytes'],
                          categories=summary['categories'],
                          largest_folders=dict(list(summary['folders'].items())[:15]),
                          error_count=len(errors), skipped_link_count=len(links),
                          report=str(dest)), indent=2))


if __name__ == '__main__':
    main()
