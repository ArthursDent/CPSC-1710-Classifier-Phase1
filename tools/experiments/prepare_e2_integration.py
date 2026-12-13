"""Verify sealed E2 inputs and summarize eligibility without training or scoring."""
import collections
import hashlib
import json
import pathlib
import sys
import tarfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE = ROOT / 'outputs/increase-n-execution-20261212'
EXTRA = ROOT / 'outputs/experiment2-extra48-20261212'
OUT = ROOT / 'outputs/experiment2-integration-prep-20261212'
sys.path.insert(0, str(BASE))
import pipeline as core


def main():
    assert not OUT.exists(), 'Use a fresh output directory; never replace a readiness report'
    freeze = core.read(BASE / 'e2-freeze/freeze.json')
    hashes = {**freeze['sources_sha256'], **freeze['artifacts_sha256']}
    for path, digest in hashes.items():
        assert core.sha(path) == digest, path
    print('Verified frozen sources/artifacts:', len(hashes), flush=True)
    old = core.read(BASE / 'audit-v2.json')['runs']
    cells = core.read(EXTRA / 'cells.json')
    assert len(cells) == 48 and all(c['partition'] == 'test' for c in cells)
    assert not ({c['match_id'] for c in cells} & {r['match_id'] for r in old})
    assert not ({c['seed'] for c in cells} & {r['seed'] for r in old})
    folders = sorted(p for p in (EXTRA / 'retrievals').iterdir() if (p / 'receipt.json').exists())
    locations, archives = {}, []
    for folder in folders:
        receipt = core.read(folder / 'receipt.json')
        archive = folder / 'evidence.tar.gz'
        assert core.sha(archive) == receipt['sha256'], archive
        ids = set(receipt['ids'])
        assert len(ids) == len(receipt['ids'])
        with tarfile.open(archive) as tar:
            checked = set()
            for member in tar:
                name = pathlib.PurePosixPath(member.name)
                if not member.isfile() or len(name.parts) != 3 or name.parts[0] != 'recordings':
                    continue
                if name.parts[1] not in ids or name.name not in ('manifest.json', 'decisions.jsonl'):
                    continue
                path = folder / 'evidence' / member.name
                assert hashlib.sha256(tar.extractfile(member).read()).hexdigest() == core.sha(path), path
                checked.add((name.parts[1], name.name))
            assert checked == {(mid, name) for mid in ids for name in ('manifest.json', 'decisions.jsonl')}
        for mid in ids:
            assert mid not in locations, mid
            locations[mid] = folder / 'evidence/recordings' / mid
        archives.append({'path': str(archive), 'sha256': receipt['sha256']})
    assert set(locations) == {c['match_id'] for c in cells}
    latest = folders[-1] / 'evidence'
    terminal = core.read(latest / 'terminal.json')
    assert terminal['completed'] == 48 and terminal['source_integrity'] and terminal['ready_for_shutdown']
    results = list(core.jsonl(latest / 'paid/results.jsonl'))
    assert len(results) == 48
    by_id = {r['match_id']: r for r in results}
    assert set(by_id) == set(locations)
    encoder = core.p.StructuredEncoder()
    encoder.vocabs_ = core.read(BASE / 'e2-freeze/preprocessing.json')['vocabulary']
    runs = []
    for cell in cells:
        mid = cell['match_id']
        folder = locations[mid]
        manifest = core.read(folder / 'manifest.json')
        for key in ('match_id', 'map', 'seed'):
            assert manifest[key] == cell[key]
        assert manifest['decision_seconds'] == 10
        records, excluded, schema, line_errors = core.selected_records(cell, folder, encoder)
        windows = core.window_indices(records)
        for history, policy, target in windows:
            assert len(history) == len(policy) == 12 and target not in history
        result = by_id[mid]
        runs.append({**cell, 'successful_decisions': len(records), 'eligible_windows': len(windows),
                     'excluded_rows': excluded, 'schema_issues': schema, 'unparseable_lines': line_errors,
                     'technical_termination': bool(result.get('model_errors') or result.get('recording_error') or result.get('error')),
                     'recording_path': str(folder), 'decisions_sha256': core.sha(folder / 'decisions.jsonl')})
    groups = []
    test = [r for r in old if r['partition'] == 'test'] + runs
    for group in sorted({r['group'] for r in test}):
        rs = [r for r in test if r['group'] == group]
        assert len(rs) == 8 and len({(r['model'], r['model_side']) for r in rs}) == 8
        groups.append({'group': group, 'eligible_runs': sum(r['eligible_windows'] > 0 for r in rs),
                       'primary_eligible': all(r['eligible_windows'] > 0 for r in rs),
                       'windows': sum(r['eligible_windows'] for r in rs)})
    summary = {'total_recordings': len(old) + len(runs), 'new_recordings': len(runs),
               'new_technical_terminations': sum(r['technical_termination'] for r in runs),
               'new_eligible_runs': sum(r['eligible_windows'] > 0 for r in runs),
               'new_eligible_windows': sum(r['eligible_windows'] for r in runs),
               'new_schema_issue_runs': sum(bool(r['schema_issues']) or bool(r['unparseable_lines']) for r in runs),
               'planned_test_groups': len(groups), 'primary_test_groups': sum(g['primary_eligible'] for g in groups),
               'frozen_files_verified': len(hashes), 'performance_scored': False, 'training_performed': False}
    OUT.mkdir()
    core.write(OUT / 'readiness.json', {'summary': summary, 'groups': groups, 'new_runs': runs,
               'archives': archives, 'terminal': terminal, 'training_partitions': freeze['training_partitions'],
               'script_sha256': core.sha(__file__)})
    print(json.dumps(summary, indent=2), flush=True)
    print(json.dumps(groups, indent=2), flush=True)


if __name__ == '__main__':
    main()
