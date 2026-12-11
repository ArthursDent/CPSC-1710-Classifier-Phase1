"""Preserve the pilot build as a main-run candidate, offline and without inference."""
from collections import Counter
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile

root = Path(__file__).resolve().parents[2]
pilot = root / 'outputs/experiment2-pilot-20261210/attempt2'
out = root / 'outputs/experiment2-freeze-20261210'
assert not out.exists(), 'Refusing to replace a freeze candidate'
snapshot = json.loads((pilot / 'snapshot.json').read_text())
hashes = snapshot['source_sha256']
assert len(hashes) == snapshot['files']
for name, expected in hashes.items():
    assert hashlib.sha256((pilot / 'tree' / name).read_bytes()).hexdigest() == expected, name

# Validate archive bytes too; the working checkout is never the source of the build.
with tarfile.open(pilot / 'build.tar.gz', 'r:gz') as archive:
    seen = set()
    build_cache = {}
    for member in archive:
        assert member.isfile() and member.name not in seen, member.name
        seen.add(member.name)
        stream = archive.extractfile(member)
        actual = hashlib.file_digest(stream, 'sha256').hexdigest()
        if member.name == 'snapshot.json':
            assert actual == hashlib.sha256((pilot / 'snapshot.json').read_bytes()).hexdigest()
        elif member.name in hashes:
            assert actual == hashes[member.name], member.name
        else:
            assert member.name.startswith('.godot/mono/temp/obj/'), member.name
            build_cache[member.name] = actual
    assert seen == set(hashes) | {'snapshot.json'} | set(build_cache)

plan_path = root / 'experiments/experiment-2-v19/main-plan.draft.json'
plan = json.loads(plan_path.read_text())
pilot_plan = json.loads((pilot / 'plan.json').read_text())
for key in ('models', 'providers', 'interface_version', 'model_developer_country', 'decision_interval_s'):
    assert plan[key] == pilot_plan[key], key
assert 'not authorized' in plan['authorization']
assert not plan.get('budget'), 'Main budget requires a separate decision after the pilot'
spec = importlib.util.spec_from_file_location('freeze_model_runner', pilot / 'tree/tools/model_runner/run.py')
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)
cells = list(runner.cells(plan))
assert len(cells) == len({cell['match_id'] for cell in cells}) == 256
assert len(plan['groups']) == 32
assert Counter(cell['playbook'] for cell in cells) == {False: 128, True: 128}
assert Counter(cell['model_side'] for cell in cells) == {'blue': 128, 'red': 128}
assert {cell['map'] for cell in cells} == {'original', 'two_site', 'fronts'}
assert all(cell['stage'] == 'main' for cell in cells)

out.mkdir()
for source, destination in ((pilot / 'build.tar.gz', 'build.tar.gz'),
                            (pilot / 'snapshot.json', 'snapshot.json'),
                            (plan_path, 'main-plan.candidate.json')):
    shutil.copy2(source, out / destination)
(out / 'cells.json').write_text(json.dumps(cells, indent=2) + '\n')
# Exercise the preserved runner's normal read-only CLI entry point as well.
with (out / 'list.log').open('w') as log:
    subprocess.run([sys.executable, str(pilot / 'tree/tools/model_runner/run.py'),
                    str(out / 'main-plan.candidate.json'), '--list'],
                   stdout=log, stderr=subprocess.STDOUT, check=True)
artifact_hashes = {name: hashlib.file_digest((out / name).open('rb'), 'sha256').hexdigest()
                   for name in ('build.tar.gz', 'snapshot.json', 'main-plan.candidate.json', 'cells.json')}
assert artifact_hashes['build.tar.gz'] == hashlib.file_digest((pilot / 'build.tar.gz').open('rb'), 'sha256').hexdigest()
manifest = dict(status='source freeze approved; main readiness pending pilot audit and launch authorization',
                source_revision=snapshot['revision'], source_files=len(hashes),
                source='outputs/experiment2-pilot-20261210/attempt2',
                artifact_directory=out.relative_to(root).as_posix(), artifacts_sha256=artifact_hashes,
                matches=len(cells), groups=32, maps=dict(Counter(c['map'] for c in cells)),
                partitions=dict(Counter(c['partition'] for c in cells)),
                source_tree_verified=True, archive_verified=True, normal_runner_list_passed=True,
                archive_build_cache_sha256=build_cache,
                paid_calls=0, main_authorized=False)
(out / 'freeze.json').write_text(json.dumps(manifest, indent=2) + '\n')
(Path(__file__).parent / 'freeze-candidate.json').write_text(json.dumps(manifest, indent=2) + '\n')
print(json.dumps(manifest, indent=2))
