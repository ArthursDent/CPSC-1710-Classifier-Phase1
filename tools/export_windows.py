"""Build and inspect the standalone Windows commercial release (no API calls).

Requires Godot 4.7.2 .NET, .NET 8 SDK and its official Windows x64 mono templates.
Exports a private project copy so the editor cannot lock Terrain3D's export DLLs.
"""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import stat
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get('GODOT') or str(Path(os.environ.get('LOCALAPPDATA', '')) /
    'Programs/GodotMono/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64.exe')
FORBIDDEN = ('experiments/', 'outputs/', 'output/', 'tools/', 'data/', 'art_source/',
    '.venv', 'tests/', 'planning/', '.git/', '.aws/', '.codex/', '.agents/', '.claude/',
    'assets/commander_networks/', 'campaign/commander/live_classifier.gd', 'addons/terrain_3d/csharp/')
RAW_SUFFIXES = ('.fbx', '.blend', '.blend1', '.py', '.pt', '.onnx', '.tpz', '.zip')
TREE_ROOT = 'assets/third_party/polyhaven_trees'
TREE_NAMES = ('fir_sapling_medium', 'fir_tree_01', 'pine_tree_01', 'tree_small_02')
FATAL = re.compile(r'(?m)(?:SCRIPT ERROR:|(?:^|\s)ERROR:|Export failed|Build FAILED)')


def pack_paths(path):
    """Read the unencrypted Godot v3/v4 PCK index, without extracting assets.

    Layout: Godot 4.7.2 core/io/file_access_pack.cpp, PackedSourcePCK::try_open_pack.
    """
    with path.open('rb') as stream:
        magic, version, major, minor, patch, flags = struct.unpack('<6I', stream.read(24))
        if magic != 0x43504447 or version not in (3, 4) or flags & 1:
            raise RuntimeError('Expected a standalone unencrypted Godot v3/v4 pack')
        file_base, directory = struct.unpack('<2Q', stream.read(16))
        stream.seek(directory)
        count, = struct.unpack('<I', stream.read(4))
        paths = []
        for _ in range(count):
            length, = struct.unpack('<I', stream.read(4))
            paths.append(stream.read(length).rstrip(b'\0').decode('utf-8').removeprefix('res://'))
            stream.read(36)  # offset, size, MD5, flags
    return sorted(paths)


def audit_pack(path):
    paths = pack_paths(path)
    forbidden = [p for p in paths if p.startswith(FORBIDDEN) or p.lower().endswith(RAW_SUFFIXES)]
    # Imported resource data has hashed paths: inspect source remaps as well.
    if forbidden:
        raise RuntimeError('Research/source files in release: ' + ', '.join(forbidden[:20]))
    raw_trees = tuple(tree + '_1k.gltf' for tree in TREE_NAMES)
    raw_payloads = [p for p in paths if
        (p.startswith(TREE_ROOT + '/') and '_1k.gltf' in p) or
        (p.startswith('.godot/imported/') and Path(p).name.startswith(raw_trees) and not p.endswith('.md5'))]
    if raw_payloads:
        raise RuntimeError('Raw tree geometry in release: ' + ', '.join(raw_payloads))
    tree_meshes = [f'{TREE_ROOT}/{tree}/{tree}_{lod}.res' for tree in TREE_NAMES for lod in ('near', 'far')]
    for required in ('balance/RTS Buildout.xlsx', 'assets/third_party/mixamo/rifle_run.res', 'world/world.tscn', *tree_meshes):
        if required not in paths and required+'.remap' not in paths:
            raise RuntimeError('Missing runtime resource: ' + required)
    if not any(p.startswith('world/terrain/data/') for p in paths):
        raise RuntimeError('Terrain region data is missing')
    return paths


def run(command, log, cwd=ROOT, timeout=900):
    with log.open('w', encoding='utf-8') as output:
        result = subprocess.run(command, cwd=cwd, stdout=output, stderr=subprocess.STDOUT, timeout=timeout)
    content = log.read_text(encoding='utf-8', errors='replace')
    if result.returncode or FATAL.search(content):
        raise RuntimeError(f'Build/check failed; see {log}')


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def remove_generated_tree(path, parent):
    """Remove a disposable copy, including read-only entries copied on Windows."""
    if path.resolve() != path or path.parent != parent:
        raise RuntimeError(f'Unexpected disposable directory: {path}')
    if not path.exists():
        return

    def retry_read_only(operation, entry, error):
        if not isinstance(error, PermissionError) or operation not in (os.rmdir, os.unlink):
            raise error
        os.chmod(entry, os.stat(entry).st_mode | stat.S_IWRITE)
        operation(entry)

    shutil.rmtree(path, onexc=retry_read_only)


def source_hashes(root=ROOT):
    paths = [root/name for name in ('project.godot', 'Modern Drone RTS.csproj',
        'Modern Drone RTS.sln', 'export_presets.cfg', 'balance/RTS Buildout.xlsx')]
    for folder in ('campaign', 'world', 'shared', 'simulation', 'csharp', 'prototype3d', 'addons'):
        paths.extend(p for p in (root/folder).rglob('*') if p.suffix in
            ('.gd', '.cs', '.gdshader', '.tscn', '.tres', '.cfg', '.json', '.bin'))
    return {str(p.relative_to(root)):digest(p) for p in sorted(paths)}


def stage_project(destination):
    destination.mkdir()
    for name in ('project.godot', 'Modern Drone RTS.csproj', 'Modern Drone RTS.sln', 'export_presets.cfg'):
        shutil.copy2(ROOT/name, destination/name)
    for name in ('campaign', 'world', 'shared', 'simulation', 'csharp', 'prototype3d', 'addons', 'assets', 'balance'):
        shutil.copytree(ROOT/name, destination/name, ignore=shutil.ignore_patterns('~*', '__pycache__'))
    # Reuse copied import products without sharing writable files or DLL handles.
    imported = ROOT/'.godot/imported'
    if imported.is_dir():
        shutil.copytree(imported, destination/'.godot/imported')
    (destination/'tools').mkdir()
    shutil.copy2(ROOT/'tools/export_notices.gd', destination/'tools/export_notices.gd')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path)
    parser.add_argument('--audit-only', type=Path, help='inspect an existing PCK')
    args = parser.parse_args()
    if args.audit_only:
        paths = audit_pack(args.audit_only.resolve())
        print(f'PASS: {len(paths)} packed paths; no excluded research/source files')
        return
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    out = (args.out or ROOT/'outputs/commercial-builds'/stamp).resolve()
    # Never write into a frozen run or an existing build.
    if not out.is_relative_to(ROOT/'outputs') or out.exists():
        raise RuntimeError('Use a new directory under outputs/commercial-builds/')
    if not out.is_relative_to(ROOT/'outputs/commercial-builds'):
        raise RuntimeError('Builds must stay under outputs/commercial-builds/')
    release = out/'windows'
    release.mkdir(parents=True)
    exe = release/'Modern Drone RTS.exe'
    sources = source_hashes()
    (out/'source-hashes.json').write_text(json.dumps(sources, indent=2), encoding='utf-8')
    stage = out/'project'
    try:
        stage_project(stage)
        staged_sources = source_hashes(stage)
        if sources != staged_sources:
            differences = [p for p in sources.keys() | staged_sources.keys()
                if sources.get(p) != staged_sources.get(p)]
            (out/'changed-sources.json').write_text(json.dumps(sorted(differences), indent=2), encoding='utf-8')
            raise RuntimeError(f'Runtime sources changed while staging; use a fresh build. Evidence: {out}')
        run([GODOT, '--headless', '--path', str(stage), '--export-release', 'Windows x64 Commercial', str(exe), '--quit'], out/'export.log', cwd=stage)
        if sources != source_hashes(stage):
            raise RuntimeError(f'Private source snapshot changed during export. Evidence: {out}')
        paths = audit_pack(exe.with_suffix('.pck'))
        (out/'pack-files.json').write_text(json.dumps(paths, indent=2), encoding='utf-8')
        shutil.copy2(ROOT/'THIRD_PARTY_NOTICES.txt', release/'THIRD_PARTY_NOTICES.txt')
        run([GODOT, '--headless', '--path', str(stage), '--script', 'tools/export_notices.gd', '--',
            str(release/'GODOT_LICENSES.txt')], out/'notices.log', cwd=stage)
        # Self-contained publishing must include the runtime; the developer SDK is not a player dependency.
        if not list(release.rglob('coreclr.dll')) or not list(release.rglob('Modern Drone RTS.dll')):
            raise RuntimeError('Export lacks self-contained .NET runtime or game assembly')
        runtimeconfigs = list(release.rglob('Modern Drone RTS.runtimeconfig.json'))
        if len(runtimeconfigs) != 1:
            raise RuntimeError('Missing or ambiguous game runtime configuration')
        frameworks = json.loads(runtimeconfigs[0].read_text())['runtimeOptions']['includedFrameworks']
        version = next(f['version'] for f in frameworks if f['name'] == 'Microsoft.NETCore.App')
        runtime_notices = ROOT/'assets/third_party/dotnet'/version
        for notice in ('LICENSE.txt', 'THIRD-PARTY-NOTICES.txt'):
            source = runtime_notices/notice
            if not source.is_file():
                raise RuntimeError(f'Retain official .NET {version} notice first: {source}')
            shutil.copy2(source, release/('DOTNET_'+notice))
        report = {'created_utc':stamp, 'executable':str(exe), 'packed_files':len(paths), 'exclusions_verified':True,
            'source_sha256':sources, 'source_stable_during_export':True,
            'source_stability_scope':'selected code, scenes, config and workbook; excludes binary assets/import cache',
            'checkout_changed_since_snapshot':sources != source_hashes(),
            'files':{str(p.relative_to(release)):digest(p)
                for p in release.rglob('*') if p.is_file()}}
    finally:
        remove_generated_tree(stage, out)
    report['staging_cleanup'] = 'complete'
    (out/'build-report.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(f'PASS: built and audited {exe}')


if __name__ == '__main__':
    main()
