"""Restore a SHA-256 indexed preservation archive to a new directory."""
import argparse
import gzip
import hashlib
import io
import json
import os
import shutil
import sqlite3
import tarfile
import tempfile
from contextlib import contextmanager
from pathlib import Path, PurePosixPath


class VolumeReader(io.RawIOBase):
    def __init__(self, paths):
        self.paths, self.position, self.current = paths, 0, None

    def readable(self):
        return True

    def read(self, size=-1):
        if size < 0:
            raise ValueError('Use bounded reads')
        pieces, remaining = [], size
        while remaining:
            if self.current is None:
                if self.position == len(self.paths):
                    break
                self.current = self.paths[self.position].open('rb')
                self.position += 1
            block = self.current.read(remaining)
            if not block:
                self.current.close()
                self.current = None
                continue
            pieces.append(block)
            remaining -= len(block)
        return b''.join(pieces)

    def readinto(self, buffer):
        data = self.read(len(buffer))
        buffer[:len(data)] = data
        return len(data)

    def close(self):
        if self.current:
            self.current.close()
        super().close()


@contextmanager
def open_shard(paths):
    if len(paths) == 1:
        with tarfile.open(paths[0], 'r:*') as archive:
            yield archive
    else:
        with VolumeReader(paths) as stream, tarfile.open(fileobj=stream, mode='r|gz') as archive:
            yield archive


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archive', type=Path, required=True)
    parser.add_argument('--dest', type=Path, required=True)
    parser.add_argument('--prefix', action='append', default=[])
    args = parser.parse_args()
    base, dest = args.archive.resolve(), args.dest.resolve()
    if os.name == 'nt' and not str(dest).startswith('\\\\?\\'):
        dest = Path('\\\\?\\' + str(dest))
    if dest.exists():
        parser.error('Restore destination must not already exist')
    receipts = json.loads((base / 'metadata-receipts.json').read_text())
    for receipt in receipts:
        path = (base / receipt['path']).resolve()
        path.relative_to(base)
        with path.open('rb') as stream:
            digest = hashlib.file_digest(stream, 'sha256').hexdigest()
        if digest != receipt['sha256'] or path.stat().st_size != receipt['bytes']:
            raise RuntimeError(f'Metadata checksum mismatch: {path.name}')
    # Transport compression keeps large indexes within connector limits.
    scratch = tempfile.TemporaryDirectory(prefix='preservation-index-')
    index = base / 'manifest.sqlite'
    if any(item['path'] == 'manifest.sqlite.gz' for item in receipts):
        index = Path(scratch.name) / 'manifest.sqlite'
        with gzip.open(base / 'manifest.sqlite.gz', 'rb') as source, index.open('xb') as target:
            shutil.copyfileobj(source, target)
    db = sqlite3.connect(index.as_uri() + '?mode=ro', uri=True)
    required = {}
    for rel, size, modified, mode, digest, shard in db.execute('SELECT * FROM files ORDER BY path'):
        path = PurePosixPath(rel)
        if path.is_absolute() or '..' in path.parts or ':' in rel or '\\' in rel:
            raise RuntimeError(f'Unsafe restore path: {rel}')
        if args.prefix and not any(rel.startswith(prefix) for prefix in args.prefix):
            continue
        required.setdefault(shard, {}).setdefault(digest, []).append((rel, size, modified, mode))
    db.close()
    scratch.cleanup()
    shards = {s['name']: s for s in json.loads((base / 'shards.json').read_text())}
    # Validate all required shard files before creating destination paths.
    shard_paths = {}
    for name in required:
        if Path(name).name != name or name not in shards:
            raise RuntimeError('Invalid shard name')
        parts = shards[name].get('volumes', [shards[name]])
        paths = []
        for part in parts:
            if Path(part['name']).name != part['name']:
                raise RuntimeError('Unsafe transport volume name')
            path = base / 'shards' / part['name']
            with path.open('rb') as stream:
                digest = hashlib.file_digest(stream, 'sha256').hexdigest()
            if digest != part['sha256'] or ('bytes' in part and path.stat().st_size != part['bytes']):
                raise RuntimeError('Transport volume checksum/size mismatch')
            paths.append(path)
        with VolumeReader(paths) as stream:
            digest = hashlib.file_digest(stream, 'sha256').hexdigest()
        if digest != shards[name]['sha256']:
            raise RuntimeError(f'Shard checksum mismatch: {name}')
        shard_paths[name] = paths
    dest.mkdir(parents=True)
    restored = 0
    for name, wanted in required.items():
        with open_shard(shard_paths[name]) as archive:
            for member in archive:
                digest = member.name.removeprefix('objects/')
                if digest not in wanted:
                    continue
                if not member.isfile() or member.name != 'objects/' + digest:
                    raise RuntimeError('Unexpected tar member')
                targets = wanted.pop(digest)
                # Read each member once, even if many paths share the same content.
                paths = [(dest / item[0]).resolve() for item in targets]
                for path in paths:
                    path.relative_to(dest)
                    path.parent.mkdir(parents=True, exist_ok=True)
                first = paths[0]
                hasher = hashlib.sha256()
                size = 0
                with archive.extractfile(member) as source, first.open('xb') as output:
                    while chunk := source.read(1024 * 1024):
                        hasher.update(chunk)
                        output.write(chunk)
                        size += len(chunk)
                if hasher.hexdigest() != digest or any(item[1] != size for item in targets):
                    raise RuntimeError('Restored object checksum/size mismatch')
                for path, item in zip(paths, targets):
                    if path != first:
                        # Independent file copies preserve later edit behavior.
                        with first.open('rb') as source, path.open('xb') as output:
                            shutil.copyfileobj(source, output)
                    os.utime(path, ns=(item[2], item[2]))
                    os.chmod(path, item[3])
                    restored += 1
                if restored % 1000 == 0:
                    print(f'Restored {restored} files', flush=True)
        if wanted:
            raise RuntimeError('Required objects absent from shard')
    db.close()
    print(json.dumps(dict(restored_files=restored, destination=str(dest))))


if __name__ == '__main__':
    main()
