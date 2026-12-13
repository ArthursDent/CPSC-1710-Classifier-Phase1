"""Download verified archive batches and exercise restoration/checkpoint reload."""
import argparse
import gzip
import hashlib
import json
import sqlite3
import subprocess
import sys
from pathlib import Path
from drive_archive_api import DriveArchive

ROOT = Path(__file__).resolve().parents[1]


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def audit_local(archive, out):
    out.relative_to(ROOT / 'outputs')
    if out.exists():
        raise RuntimeError('Use a new audit report directory')
    complete = json.loads((archive / 'COMPLETE.json').read_text())
    for name, key in (('summary.json', 'summary_sha256'), ('metadata-receipts.json', 'metadata_receipts_sha256')):
        if sha(archive / name) != complete[key]:
            raise RuntimeError('Completion record mismatch: ' + name)
    for row in json.loads((archive / 'metadata-receipts.json').read_text()):
        path = (archive / row['path']).resolve()
        path.relative_to(archive)
        if sha(path) != row['sha256'] or path.stat().st_size != row['bytes'] or not row['remote_verified']:
            raise RuntimeError('Final metadata mismatch: ' + row['path'])
    with gzip.open(archive / 'manifest.sqlite.gz', 'rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != sha(archive / 'manifest.sqlite'):
            raise RuntimeError('Compressed index differs from original SQLite')
    summary = json.loads((archive / 'summary.json').read_text())
    if summary['errors'] or summary['source_file_count'] != summary['candidates']:
        raise RuntimeError('Archive has unresolved coverage gaps')
    db = sqlite3.connect((archive / 'manifest.sqlite').as_uri() + '?mode=ro', uri=True)
    if db.execute('PRAGMA integrity_check').fetchone()[0] != 'ok':
        raise RuntimeError('SQLite integrity failure')
    count, total = db.execute('SELECT COUNT(*),SUM(bytes) FROM files').fetchone()
    if (count, total) != (summary['source_file_count'], summary['logical_bytes']):
        raise RuntimeError('Summary/index count mismatch')
    if db.execute('SELECT COUNT(*) FROM files f LEFT JOIN objects o ON f.sha256=o.sha256 WHERE o.sha256 IS NULL OR f.bytes<>o.bytes OR f.shard<>o.shard').fetchone()[0]:
        raise RuntimeError('Unresolved index object references')
    providers = json.loads((archive / 'connected-provider-metadata.json').read_text())
    providers.extend(json.loads(path.read_text()) for path in (archive / 'connected-upload-queue').glob('*.response.json'))
    shard_parent = json.loads((archive / 'drive-routing.json').read_text())['shards_id']
    shards = json.loads((archive / 'shards.json').read_text())
    component_count = 0
    for shard in shards:
        objects = db.execute('SELECT COUNT(*) FROM objects WHERE shard=?', (shard['name'],)).fetchone()[0]
        if objects != shard['objects'] or not shard['extraction_verified'] or not shard['remote_sha256_verified']:
            raise RuntimeError('Shard object ledger mismatch: ' + shard['name'])
        for component in shard.get('volumes', [shard]):
            if not any(p['name'] == component['name'] and p.get('sha256Checksum') == component['sha256'] and int(p.get('size', -1)) == component['bytes'] and shard_parent in p.get('parents', []) for p in providers):
                raise RuntimeError('Missing provider verification: ' + component['name'])
            component_count += 1
    cleanup_candidates = []  # Review evidence only; this function never deletes.
    for stamp in ('20261212T050213Z', '20261212T114751Z', '20261212T115358Z', '20261212T120848Z'):
        prefix = 'outputs/commercial-smoke/' + stamp + '/player/'
        rows = list(db.execute('SELECT path,bytes,sha256 FROM files WHERE path LIKE ?', (prefix + '%',)))
        actual = {path.relative_to(ROOT).as_posix() for path in (ROOT / prefix).rglob('*') if path.is_file()}
        if not rows or actual != {row[0] for row in rows}:
            raise RuntimeError('Cleanup folder/index path mismatch: ' + prefix)
        for path, size, digest in rows:
            source = ROOT / path
            if source.is_symlink() or source.stat().st_size != size or sha(source) != digest:
                raise RuntimeError('Cleanup candidate changed since preservation: ' + path)
        cleanup_candidates.append(dict(path=prefix, files=len(rows), bytes=sum(row[1] for row in rows), all_source_sha256_match_archive=True))
    db.close()
    report = dict(passed=True, source_file_count=count, logical_bytes=total, shards=len(shards), provider_verified_components=component_count,
                  compressed_index_verified=True, metadata_chain_verified=True, cleanup_candidates=cleanup_candidates, source_files_deleted=0)
    out.mkdir()
    (out / 'audit.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archive', type=Path, required=True)
    parser.add_argument('--out', type=Path)
    parser.add_argument('--rclone', type=Path)
    parser.add_argument('--config', type=Path)
    parser.add_argument('--index-status', action='store_true', help='Read committed index counts only; no download or restore')
    parser.add_argument('--audit-local', action='store_true', help='Verify final local index and recorded provider receipts; no download or deletion')
    args = parser.parse_args()
    if args.audit_local:
        if not args.out:
            parser.error('--out is required for the audit report')
        audit_local(args.archive.resolve(), args.out.resolve())
        return
    if args.index_status:
        archive = args.archive.resolve()
        db = sqlite3.connect((archive / 'manifest.sqlite').as_uri() + '?mode=ro', uri=True, timeout=10)
        count, total = db.execute('SELECT COUNT(*),COALESCE(SUM(bytes),0) FROM files').fetchone()
        unique_count, unique_total = db.execute('SELECT COUNT(*),COALESCE(SUM(bytes),0) FROM objects').fetchone()
        db.close()
        scope = json.loads((archive / 'scope.json').read_text())
        print(json.dumps(dict(committed_files=count, candidates=scope['file_candidates'], logical_bytes=total,
                             unique_objects=unique_count, unique_bytes=unique_total)), flush=True)
        return
    if not all((args.out, args.rclone, args.config)):
        parser.error('--out, --rclone and --config are required for restoration verification')
    archive, out = args.archive.resolve(), args.out.resolve()
    out.relative_to(ROOT / 'outputs')
    if out.exists():
        parser.error('Use a new validation directory')
    out.mkdir()
    (out / 'shards').mkdir()
    source = sqlite3.connect((archive / 'manifest.sqlite').as_uri() + '?mode=ro', uri=True, timeout=120)
    snapshot = sqlite3.connect(out / 'manifest.sqlite')
    source.backup(snapshot)
    source.close()
    selected = [
        'assets/commander_networks/identity.pt',
        'experiments/neural_network_practice.py',
        'outputs/neural-practice-adaptation-20261205/original.py',
        'outputs/increase-n-execution-20261212/e2-freeze/country-transformer-seed0.pt',
    ]
    raw = snapshot.execute("SELECT path FROM files WHERE path LIKE 'data/matches/%/manifest.json' ORDER BY path LIMIT 1").fetchone()
    if raw:
        selected.append(raw[0])
    rows = {}
    for name in selected:
        row = snapshot.execute('SELECT sha256,shard FROM files WHERE path=?', (name,)).fetchone()
        if not row:
            raise RuntimeError(f'Selected sample not indexed yet: {name}')
        rows[name] = row
    snapshot.close()
    required = {row[1] for row in rows.values()}
    shards = [item for item in json.loads((archive / 'shards.json').read_text()) if item['name'] in required]
    if {item['name'] for item in shards} != required:
        raise RuntimeError('Sample batch not verified yet')
    (out / 'shards.json').write_text(json.dumps(shards, indent=2))
    receipts = [dict(path=name, bytes=(out / name).stat().st_size, sha256=sha(out / name))
                for name in ('manifest.sqlite', 'shards.json')]
    (out / 'metadata-receipts.json').write_text(json.dumps(receipts, indent=2))
    with (out / 'download.log').open('w', encoding='utf-8') as log:
        drive = DriveArchive(args.rclone.resolve(), args.config.resolve(), archive, log)
        for item in shards:
            matches = [entry for entry in drive.children(drive.route['shards_id'], item['name'])
                       if entry.get('sha256Checksum') == item['sha256']]
            if not matches:
                raise RuntimeError('Required verified batch is missing by parent ID')
            drive.verify(matches[0]['id'], item['sha256'], item['bytes'])
            result = subprocess.run([str(args.rclone.resolve()), 'backend', 'copyid', 'cleanup_archive:', matches[0]['id'],
                str(out / 'shards' / item['name']),
                '--config', str(args.config.resolve()), '--contimeout', '30s', '--timeout', '2m'], stdout=log, stderr=log)
            if result.returncode or sha(out / 'shards' / item['name']) != item['sha256']:
                raise RuntimeError('Downloaded archive shard failed verification')
    command = [sys.executable, str(ROOT / 'tools/restore_preservation.py'), '--archive', str(out), '--dest', str(out / 'restored')]
    for name in selected:
        command.extend(['--prefix', name])
    with (out / 'restore.log').open('w', encoding='utf-8') as log:
        result = subprocess.run(command, stdout=log, stderr=log)
    if result.returncode:
        raise RuntimeError('Normal restorer entry point failed')
    verified = []
    for name, (digest, shard) in rows.items():
        if sha(out / 'restored' / name) != digest or sha(ROOT / name) != digest:
            raise RuntimeError(f'Restored/source sample mismatch: {name}')
        verified.append(dict(path=name, sha256=digest, shard=shard))
    import torch
    checkpoints = []
    for name in selected:
        if name.endswith('.pt'):
            checkpoint = torch.load(out / 'restored' / name, map_location='cpu', weights_only=True)
            checkpoints.append(dict(path=name, type=type(checkpoint).__name__,
                                    keys=sorted(str(k) for k in checkpoint) if isinstance(checkpoint, dict) else None))
    report = dict(passed=True, downloaded_shards=len(shards), samples=verified,
                  checkpoint_reloads=checkpoints, training_performed=False, scoring_performed=False)
    (out / 'verification.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2), flush=True)


if __name__ == '__main__':
    main()
