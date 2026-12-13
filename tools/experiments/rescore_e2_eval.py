"""Deterministic rescoring of the December 12 E2 follow-ups, then fresh paper figures.

Their score() steps loaded checkpoints without model.eval(), so dropout was active on test.
The sealed scripts are hashed by their seals and stay unchanged: this copies each sealed
input folder to a fresh one, patches the shared scoring helpers to call eval(), and reruns
the original score(), the independent verifiers and the figure builder there.
Sealed originals are only read. No fitting.
"""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import time

import torch
from threadpoolctl import threadpool_limits

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import e1_e2_transfer as tx
import e2_model_identity as mi
import e2_identity_prediction as ip
import verify_e2_model_identity as vmi
import verify_e2_identity_prediction as vip
import build_e2_paper_figures as figures

ROOT = tx.ROOT
SUFFIX = '-eval-20261213'
SCORE_OUTPUTS = {'pre-score.json', 'results.json', 'run-scores.json', 'test-predictions.npz',
                 'test-probabilities.npz', 'test-windows.json', 'verification.json'}
REASON = ('Deterministic rescoring: the original score() ran without model.eval() (dropout active). '
          'Same sealed checkpoints, data, plan and script; only eval mode differs.')


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def fresh_copy(source):
    target = source.with_name(source.name + SUFFIX)
    assert not target.exists(), f'Never overwrite {target}'
    shutil.copytree(source, target, ignore=lambda d, names: [n for n in names if Path(d) == source and n in SCORE_OUTPUTS])
    # Every sealed file under the source must be copied byte-for-byte.
    for path, digest in json.loads((source / 'seal.json').read_text(encoding='utf-8-sig'))['hashes'].items():
        path = Path(path)
        if source in path.parents:
            assert sha(target / path.relative_to(source)) == digest, path
    (target / 'rescore.json').write_text(json.dumps({'time_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
        'source': str(source), 'reason': REASON, 'wrapper_sha256': sha(__file__)}, indent=2), encoding='utf-8')
    return target


def patch_eval():
    s = tx.scoring
    identity, policy = s.identity_prob, s.policy_prob

    def identity_eval(model, sequence):
        model.eval()
        return identity(model, sequence)

    def policy_eval(model, part):
        model.eval()
        return policy(model, part)
    s.identity_prob, s.policy_prob = identity_eval, policy_eval


def main():
    patch_eval()
    transfer_dir = fresh_copy(tx.OUT)
    tx.OUT = transfer_dir
    tx.score()
    subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(transfer_dir / 'verify-results.ps1')], check=True)

    mi.OUT = fresh_copy(mi.OUT)
    mi.score()
    vmi.OUT = mi.OUT
    vmi.main()

    ip.OUT, ip.IDENTITY = fresh_copy(ip.OUT), mi.OUT
    ip.score()
    vip.OUT = ip.OUT
    vip.main()

    figures.OUT = ROOT / 'outputs/experiment2-paper-figures-20261213-eval'
    figures.CLS, figures.PRED = mi.OUT, ip.OUT
    figures.main()


if __name__ == '__main__':
    torch.set_num_threads(4)
    with threadpool_limits(limits=4):
        main()
