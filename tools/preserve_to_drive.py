"""Preserve files to a new, indexed Drive archive. Never alters source files.

Identical contents are stored once in SHA-256 named tar members. The index maps
every original relative path to a member. Only newly generated staging shards
are removed, after extraction verification and remote SHA-256 agreement.
"""
import argparse
import csv
import gzip
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import tarfile
import time
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

from inventory_outputs import category
from drive_archive_api import DriveArchive

ROOT = Path(__file__).resolve().parents[1]
SCOPES = ('outputs', 'output', 'data', 'experiments', 'tools', 'planning',
          'art_source', 'assets', 'addons', 'balance', 'campaign', 'csharp',
          'export_templates', 'feature_profiles', 'prototype3d', 'script_templates',
          'shared', 'simulation', 'tests', 'text_editor_themes', 'world')
ROOT_FILES = ('.gitattributes', '.gitignore', 'AGENTS.md', 'export_presets.cfg',
              'Modern Drone RTS.csproj', 'Modern Drone RTS.sln', 'project.godot',
              'README.md', 'THIRD_PARTY_NOTICES.txt')
PRIVATE_PARTS = {'.aws', '.codex', '.agents', '.ssh', '.claude'}


def source_path(path):
    # Extended Windows paths avoid the legacy 260-character file API limit.
    absolute = os.path.abspath(path)
    return Path('\\\\?\\' + absolute) if os.name == 'nt' and not absolute.startswith('\\\\?\\') else Path(absolute)


def sha(path):
    path = source_path(path)
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def emit(event, **values):
    print(json.dumps(dict(event=event, utc=datetime.now(timezone.utc).isoformat(), **values)), flush=True)


class HashReader:
    def __init__(self, stream):
        self.stream, self.digest = stream, hashlib.sha256()

    def read(self, size=-1):
        data = self.stream.read(size)
        self.digest.update(data)
        return data


def hashed_inputs(paths, workers):
    def inspect(item):
        rel, path = item
        path = source_path(path)
        try:
            stat = path.stat()
            digest = sha(path)
            after = path.stat()
            if (stat.st_size, stat.st_mtime_ns) != (after.st_size, after.st_mtime_ns):
                raise OSError('Source changed during hashing; retained locally, not accepted in archive')
            return rel, path, stat, digest, None
        except OSError as exc:
            return rel, path, None, None, exc

    # Bound both memory and concurrent file handles; tar/index writes stay serial.
    with ThreadPoolExecutor(max_workers=workers) as executor:
        iterator, pending = iter(paths), deque()
        for _ in range(workers * 4):
            item = next(iterator, None)
            if item is None:
                break
            pending.append(executor.submit(inspect, item))
        while pending:
            future = pending.popleft()
            item = next(iterator, None)
            if item is not None:
                pending.append(executor.submit(inspect, item))
            yield future.result()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', required=True)
    parser.add_argument('--rclone', type=Path, required=True)
    parser.add_argument('--config', type=Path, required=True)
    parser.add_argument('--remote', default='cleanup_archive:')
    parser.add_argument('--shard-mib', type=int, default=512)
    parser.add_argument('--hash-workers', type=int, default=16)
    parser.add_argument('--evidence-from', type=Path, help='Reuse a verified bundle only if all current ref tips match')
    parser.add_argument('--resume', action='store_true', help='Continue an unsealed archive without replacing stored source snapshots')
    args = parser.parse_args()
    out = (ROOT / args.out).resolve()
    out.relative_to(ROOT / 'outputs')
    if out.exists() and not args.resume:
        parser.error('Use a new archive directory; existing archives are immutable.')
    if args.resume and (not out.exists() or (out / 'COMPLETE.json').exists()):
        parser.error('Resume requires an existing unsealed archive')
    if not 64 <= args.shard_mib <= 4096:
        parser.error('shard-mib must be between 64 and 4096')
    if not 1 <= args.hash_workers <= 32:
        parser.error('hash-workers must be between 1 and 32')
    out.mkdir(exist_ok=args.resume)
    (out / 'staging').mkdir(exist_ok=args.resume)
    (out / 'evidence').mkdir(exist_ok=args.resume)
    log = (out / 'transfer.log').open('a', encoding='utf-8')
    remote = args.remote.rstrip('/') + '/' + out.name if args.remote.endswith(':') else args.remote.rstrip('/') + '/' + out.name
    errors, skipped, shards = [], [], []
    if args.resume:
        shards = json.loads((out / 'shards.json').read_text())
        if (out / 'read-errors.json').exists():
            errors = json.loads((out / 'read-errors.json').read_text())
    drive = DriveArchive(args.rclone.resolve(), args.config.resolve(), out, log)

    def upload(path, destination):
        return drive.upload(path, shard='/shards/' in destination)

    def upload_shard(path):
        digest = sha(path)
        if not drive.external or path.stat().st_size <= 96 * 1024**2:
            return upload(path, remote + '/shards/' + path.name), None
        volumes = []
        with path.open('rb') as source:
            number = 1
            while True:
                first = source.read(1024 * 1024)
                if not first:
                    break
                volume = path.with_name(path.name + f'.volume-{number:04d}')
                expected = hashlib.sha256()
                # Regenerate this run's transport scratch after an interruption.
                with volume.open('wb') as target:
                    target.write(first)
                    expected.update(first)
                    size = len(first)
                    while size < 96 * 1024**2:
                        block = source.read(min(1024 * 1024, 96 * 1024**2 - size))
                        if not block:
                            break
                        target.write(block)
                        expected.update(block)
                        size += len(block)
                volumes.append(dict(name=volume.name, bytes=size, sha256=expected.hexdigest()))
                number += 1
        def transfer(item):
            volume = path.with_name(item['name'])
            actual = upload(volume, remote + '/shards/' + volume.name)
            if actual != item['sha256']:
                raise RuntimeError('Transport volume hash mismatch')
            if volume.parent.resolve() != (out / 'staging').resolve():
                raise RuntimeError('Unsafe transport staging path')
            volume.unlink()
        with ThreadPoolExecutor(max_workers=3) as pool:
            list(pool.map(transfer, volumes))
        return digest, volumes

    def record_error(path, error):
        errors.append(dict(path=str(path), error=str(error)))

    def excluded(path):
        rel = path.relative_to(ROOT).as_posix()
        parts = set(path.relative_to(ROOT).parts)
        private = (parts & PRIVATE_PARTS or path.name.lower() == '.env'
                   or path.name.lower().startswith('.env.') or path.name == '.mcp.json'
                   or path.name in {'rclone.conf', 'id_rsa', 'id_ed25519'})
        return (private or rel.startswith('outputs/cleanup-upload-bootstrap-')
                or rel.startswith('outputs/preservation-drive-')
                or path == out or out in path.parents)

    # Git history and working changes are independent of ignored research files.
    reuse_bundle = None
    if args.resume:
        reuse_bundle = out / 'evidence/git-history.bundle'
    elif args.evidence_from:
        reuse_bundle = args.evidence_from.resolve() / 'git-history.bundle'
        bundle_heads = subprocess.check_output(['git', 'bundle', 'list-heads', str(reuse_bundle)], cwd=ROOT, text=True)
        bundle_refs = dict((line.split(' ', 1)[1], line.split(' ', 1)[0]) for line in bundle_heads.splitlines())
        current_heads = subprocess.check_output(['git', 'show-ref'], cwd=ROOT, text=True)
        current_refs = dict((line.split(' ', 1)[1], line.split(' ', 1)[0]) for line in current_heads.splitlines())
        if any(bundle_refs.get(ref) != digest for ref, digest in current_refs.items()):
            raise RuntimeError('Current refs differ from reusable Git bundle; create a fresh bundle instead')
        shutil.copyfile(reuse_bundle, out / 'evidence/git-history.bundle')
    for name, command in (
        ('git-history.bundle', ['git', 'bundle', 'create', str(out / 'evidence/git-history.bundle'), '--all']),
        ('git-status.txt', ['git', 'status', '--short']),
        ('git-diff.patch', ['git', 'diff', 'HEAD', '--binary'])):
        if args.resume or (name == 'git-history.bundle' and reuse_bundle):
            continue
        result = subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if result.returncode:
            raise RuntimeError(f'{command[:3]} failed: {result.stderr.decode(errors="replace")}')
        if name != 'git-history.bundle':
            (out / 'evidence' / name).write_bytes(result.stdout)
    bundle_check = subprocess.run(['git', 'bundle', 'verify', str(out / 'evidence/git-history.bundle')],
                                  cwd=ROOT, capture_output=True)
    if bundle_check.returncode:
        raise RuntimeError('Git bundle verification failed')
    if not args.resume:
        (out / 'evidence/git-bundle-verification.txt').write_bytes(bundle_check.stdout + bundle_check.stderr)

    seal = json.loads((ROOT / 'outputs/increase-n-execution-20261212/e2-freeze/freeze.json').read_text())
    frozen = {**seal['sources_sha256'], **seal['artifacts_sha256']}
    for path, digest in frozen.items():
        if sha(Path(path)) != digest:
            raise RuntimeError(f'Original frozen source/artifact hash failed: {path}')
    candidate = json.loads((ROOT / 'experiments/experiment-2-v19/freeze-candidate.json').read_text())
    for name, digest in candidate['artifacts_sha256'].items():
        if sha(ROOT / candidate['artifact_directory'] / name) != digest:
            raise RuntimeError(f'Frozen v19 archive mismatch: {name}')
    emit('frozen_hashes_verified', original_files=len(frozen), v19_artifacts=len(candidate['artifacts_sha256']))

    paths = []
    for scope in SCOPES:
        start = ROOT / scope
        if not start.exists():
            continue
        for directory, dirs, files in os.walk(start, followlinks=False,
                                               onerror=lambda exc: record_error('scan', exc)):
            for name in list(dirs):
                path = Path(directory) / name
                if excluded(path) or path.is_symlink() or path.is_junction():
                    skipped.append(dict(path=path.relative_to(ROOT).as_posix(),
                                        reason='private-or-generated-archive' if excluded(path) else 'link-not-followed'))
                    dirs.remove(name)
            for name in files:
                path = Path(directory) / name
                if excluded(path) or path.is_symlink():
                    skipped.append(dict(path=path.relative_to(ROOT).as_posix(), reason='private-or-link'))
                else:
                    paths.append((path.relative_to(ROOT).as_posix(), path))
    for name in (*ROOT_FILES, *(p.name for p in ROOT.glob('Play*.cmd'))):
        path = ROOT / name
        if path.is_file():
            paths.append((name, path))
    for path in (out / 'evidence').iterdir():
        paths.append(('_archive-evidence/' + path.name, path))

    priorities = {'preserve-model-or-tensor': 0, 'preserve-source': 1,
                  'preserve-source-and-context': 1, 'preserve-research': 2,
                  'preserve-visual-or-art': 3, 'review-before-cleanup': 4,
                  'cache-candidate': 5, 'dependency-review': 6}
    def priority(item):
        rel = item[0]
        if rel.startswith('experiments/neural_network_practice') or rel.startswith('experiments/neural-network-practice/'):
            return 1, rel
        return priorities.get(category(rel), 1), rel
    paths.sort(key=priority)
    (out / 'scope.json').write_text(json.dumps(dict(scopes=SCOPES, root_files=ROOT_FILES,
        file_candidates=len(paths), skipped=skipped,
        limitations=['Point-in-time per-file snapshot, not an atomic whole-checkout snapshot.',
                     'Links are recorded but external targets are not traversed.',
                     'Machine configuration, authentication bootstrap and secrets are excluded.',
                     'Top-level .venv and .godot are not in scope; output-local environments are included.']), indent=2))
    db = sqlite3.connect(out / 'manifest.sqlite')
    db.execute('CREATE TABLE IF NOT EXISTS files(path TEXT PRIMARY KEY, bytes INTEGER, modified_ns INTEGER, mode INTEGER, sha256 TEXT, shard TEXT)')
    db.execute('CREATE TABLE IF NOT EXISTS objects(sha256 TEXT PRIMARY KEY, bytes INTEGER, shard TEXT)')
    objects = dict(db.execute('SELECT sha256,shard FROM objects'))
    existing_files = {row[0] for row in db.execute('SELECT path FROM files')}
    candidate_count = len({item[0] for item in paths} | existing_files)
    current_members = {}
    tar = None
    shard_path = None
    logical_bytes = db.execute('SELECT COALESCE(SUM(bytes),0) FROM files').fetchone()[0]
    unique_bytes = db.execute('SELECT COALESCE(SUM(bytes),0) FROM objects').fetchone()[0]
    processed, current_size = len(existing_files), 0
    last_emit = time.monotonic()

    def finish_shard():
        nonlocal tar, shard_path, current_members, current_size
        if tar is None:
            return
        tar.close()
        # Exercise tar extraction for every stored object without writing source paths.
        verified = {}
        with tarfile.open(shard_path, 'r:*') as archive:
            for member in archive:
                expected = member.name.removeprefix('objects/')
                if not member.isfile() or expected not in current_members:
                    raise RuntimeError('Unexpected tar member')
                with archive.extractfile(member) as stream:
                    actual = hashlib.file_digest(stream, 'sha256').hexdigest()
                if actual != expected or member.size != current_members[expected]:
                    raise RuntimeError('Tar extraction hash mismatch')
                verified[expected] = member.size
        if verified != current_members:
            raise RuntimeError('Missing tar members')
        destination = remote + '/shards/' + shard_path.name
        digest, volumes = upload_shard(shard_path)
        shards.append(dict(name=shard_path.name, bytes=shard_path.stat().st_size,
                           sha256=digest, objects=len(verified), extraction_verified=True,
                           remote_sha256_verified=True))
        if volumes:
            shards[-1]['volumes'] = volumes
        db.commit()
        (out / 'shards.json').write_text(json.dumps(shards, indent=2))
        (out / 'read-errors.json').write_text(json.dumps(errors, indent=2))
        emit('shard_verified', shard=shard_path.name, archive_bytes=shards[-1]['bytes'],
             processed_files=processed, logical_bytes=logical_bytes, unique_bytes=unique_bytes)
        # Only this run's generated staging shard is removed. Originals never are.
        if shard_path.parent.resolve() != (out / 'staging').resolve() or not shard_path.name.startswith('part-'):
            raise RuntimeError('Unsafe staging cleanup path')
        shard_path.unlink()
        tar, shard_path, current_members, current_size = None, None, {}, 0

    # Reconcile verified batches by file ID, then recover a fully written staging
    # batch left by a failed network verification. No stored source rows change.
    for item in shards:
        for component in item.get('volumes', [item]):
            matches = [entry for entry in drive.children(drive.route['shards_id'], component['name'])
                       if entry.get('sha256Checksum') == component['sha256']]
            if not matches:
                raise RuntimeError('Previously verified batch is missing from archive folder ID')
            drive.verify(matches[0]['id'], component['sha256'], component['bytes'])
    if args.resume:
        for staged in sorted((out / 'staging').glob('part-*.tar.gz')):
            if any(item['name'] == staged.name for item in shards):
                continue
            recovered = {}
            with tarfile.open(staged, 'r:*') as archive:
                for member in archive:
                    digest = member.name.removeprefix('objects/')
                    if not member.isfile() or member.name != 'objects/' + digest:
                        raise RuntimeError('Unexpected interrupted-batch member')
                    with archive.extractfile(member) as stream:
                        if hashlib.file_digest(stream, 'sha256').hexdigest() != digest:
                            raise RuntimeError('Interrupted batch extraction checksum failed')
                    recovered[digest] = member.size
            digest, volumes = upload_shard(staged)
            for obj, size in recovered.items():
                if obj not in objects:
                    objects[obj] = staged.name
                    db.execute('INSERT INTO objects VALUES(?,?,?)', (obj, size, staged.name))
                    unique_bytes += size
            shards.append(dict(name=staged.name, bytes=staged.stat().st_size, sha256=digest,
                               objects=len(recovered), extraction_verified=True,
                               remote_sha256_verified=True, recovered_after_interrupt=True))
            if volumes:
                shards[-1]['volumes'] = volumes
            db.commit()
            (out / 'shards.json').write_text(json.dumps(shards, indent=2))
            emit('batch_recovered', shard=staged.name, objects=len(recovered))
            if staged.parent.resolve() != (out / 'staging').resolve():
                raise RuntimeError('Unsafe interrupted staging cleanup path')
            staged.unlink()
    emit('inventory_ready', files=candidate_count, already_indexed=processed, remote=remote,
         skipped=len(skipped), errors=len(errors), hash_workers=args.hash_workers)
    pending_paths = [item for item in paths if item[0] not in existing_files]
    for rel, path, stat, digest, error in hashed_inputs(pending_paths, args.hash_workers):
        try:
            if error:
                raise error
            if digest not in objects:
                if tar is not None and current_size + stat.st_size > args.shard_mib * 1024**2:
                    finish_shard()
                if shutil.disk_usage(out).free < stat.st_size + 4 * 1024**3:
                    raise RuntimeError('Insufficient local staging space; originals retained')
                if tar is None:
                    shard_path = out / 'staging' / f'part-{len(shards)+1:05d}.tar.gz'
                    tar = tarfile.open(shard_path, 'x:gz', format=tarfile.PAX_FORMAT, compresslevel=1)
                info = tarfile.TarInfo('objects/' + digest)
                info.size, info.mode, info.mtime = stat.st_size, 0o644, 0
                with path.open('rb') as stream:
                    reader = HashReader(stream)
                    tar.addfile(info, reader)
                after = path.stat()
                if reader.digest.hexdigest() != digest or (stat.st_size, stat.st_mtime_ns) != (after.st_size, after.st_mtime_ns):
                    raise RuntimeError(f'Source changed during archive read: {rel}')
                current_members[digest] = stat.st_size
                current_size += stat.st_size
                objects[digest] = shard_path.name
                db.execute('INSERT INTO objects VALUES(?,?,?)', (digest, stat.st_size, shard_path.name))
                unique_bytes += stat.st_size
            db.execute('INSERT INTO files VALUES(?,?,?,?,?,?)',
                       (rel, stat.st_size, stat.st_mtime_ns, stat.st_mode, digest, objects[digest]))
            logical_bytes += stat.st_size
            processed += 1
            if time.monotonic() - last_emit > 20:
                emit('progress', processed_files=processed, candidates=candidate_count,
                     logical_bytes=logical_bytes, unique_bytes=unique_bytes, errors=len(errors))
                last_emit = time.monotonic()
        except OSError as exc:
            record_error(rel, exc)
    finish_shard()
    db.commit()
    # A resumed pass can recover a path skipped by an earlier transient error.
    # Keep the history, and clear an error only after indexed bytes match source.
    unresolved, resolved = [], []
    for issue in errors:
        row = db.execute('SELECT sha256 FROM files WHERE path=?', (issue['path'],)).fetchone()
        try:
            recovered = row is not None and sha(ROOT / issue['path']) == row[0]
        except OSError:
            recovered = False
        (resolved if recovered else unresolved).append(issue)
    if resolved:
        history_path = out / 'resolved-errors.json'
        history = json.loads(history_path.read_text()) if history_path.exists() else []
        history.extend(dict(**issue, resolution='Indexed bytes match source after retry') for issue in resolved)
        history_path.write_text(json.dumps(history, indent=2))
    errors = unresolved
    (out / 'read-errors.json').write_text(json.dumps(errors, indent=2))
    for path, digest in frozen.items():
        rel = Path(path).relative_to(ROOT).as_posix()
        row = db.execute('SELECT sha256 FROM files WHERE path=?', (rel,)).fetchone()
        if not row or row[0] != digest or sha(Path(path)) != digest:
            raise RuntimeError(f'Frozen-file coverage/integrity failure: {rel}')
    with gzip.open(out / 'files.csv.gz', 'wt', encoding='utf-8', newline='') as stream:
        writer = csv.writer(stream)
        writer.writerow(['path', 'bytes', 'modified_ns', 'mode', 'sha256', 'shard'])
        writer.writerows(db.execute('SELECT * FROM files ORDER BY path'))
    integrity = db.execute('PRAGMA integrity_check').fetchone()[0]
    if integrity != 'ok':
        raise RuntimeError('Manifest SQLite integrity check failed')
    db.close()
    with (out / 'manifest.sqlite').open('rb') as source, gzip.open(out / 'manifest.sqlite.gz', 'wb', compresslevel=6) as target:
        shutil.copyfileobj(source, target)
    summary = dict(status='verified-with-read-errors' if errors else 'verified',
        created_utc=datetime.now(timezone.utc).isoformat(), remote=remote,
        source_file_count=processed, candidates=candidate_count, logical_bytes=logical_bytes,
        unique_objects=len(objects), unique_bytes=unique_bytes, shards=len(shards),
        errors=errors, skipped_count=len(skipped), original_frozen_files_verified=len(frozen),
        v19_artifacts_verified=len(candidate['artifacts_sha256']), source_files_deleted=0,
        archive_format='sha256-content-addressed-tar-gzip-v2-volumes',
        metadata_uploads='See metadata-receipts.json for final remote verification')
    (out / 'summary.json').write_text(json.dumps(summary, indent=2))
    shutil.copyfile(ROOT / 'tools/restore_preservation.py', out / 'restore_preservation.py')
    (out / 'README.md').write_text(
        '# Modern Drone RTS private preservation archive\n\n'
        'Download this directory, including shards/. Each original relative path is in '
        'manifest.sqlite.gz and files.csv.gz. The restorer decompresses the SQLite index automatically. Identical bytes are stored once under objects/SHA256 '
        'in the tar shards. Some compressed shards are stored as ordered transport '
        'volumes; the restorer reads them directly and verifies both volume and whole-shard '
        'hashes. This is a private backup, not a distributable game package.\n\n'
        'Restore to a NEW directory with Python 3: `python restore_preservation.py '
        '--archive . --dest /path/to/new-folder`. Use `--prefix data/` (repeatable) for '
        'a subset. The restorer refuses existing targets, verifies shard and object hashes, '
        'and reconstructs original relative paths. _archive-evidence/ contains a verified '
        'Git bundle plus the working diff/status. Link targets are recorded in scope.json, '
        'not traversed. Read summary.json for errors before considering any cleanup. '
        'Credentials, private machine configuration, top-level .venv/.godot and the '
        'upload bootstrap are excluded. Sources were never removed.\n', encoding='utf-8')
    receipts = []
    metadata_names = ['manifest.sqlite.gz', 'files.csv.gz', 'scope.json', 'shards.json',
                      'summary.json', 'read-errors.json', 'restore_preservation.py', 'README.md']
    if (out / 'resolved-errors.json').exists():
        metadata_names.append('resolved-errors.json')
    for name in metadata_names:
        path = out / name
        digest = upload(path, remote + '/' + name)
        receipts.append(dict(path=name, bytes=path.stat().st_size, sha256=digest, remote_verified=True))
    (out / 'metadata-receipts.json').write_text(json.dumps(receipts, indent=2))
    upload(out / 'metadata-receipts.json', remote + '/metadata-receipts.json')
    (out / 'COMPLETE.json').write_text(json.dumps(dict(summary_sha256=sha(out / 'summary.json'),
        metadata_receipts_sha256=sha(out / 'metadata-receipts.json'), archive_url=drive.route['archive_url']), indent=2))
    upload(out / 'COMPLETE.json', remote + '/COMPLETE.json')
    emit('archive_complete', **summary)


if __name__ == '__main__':
    main()
