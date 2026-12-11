"""Offline logistic next-order-set baseline on the original predictor's group split."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import warnings

import numpy as np
from sklearn.exceptions import ConvergenceWarning
from sklearn.linear_model import LogisticRegression

import neural_network_practice_codex as practice

ROOT = Path(__file__).resolve().parents[2]
REFERENCE = Path('C:/dev/neural-network-practice/w12-test-predictor-results.json')


def inputs(part, commanders):
    """Fixed-position history plus the same identity information as the policy embedding."""
    x = part['x'].numpy()
    mask = part['mask'].numpy()
    last = mask.sum(1).astype(int)-1
    assert np.all(last >= 0)
    identity = np.eye(len(commanders), dtype=np.float32)[part['commander'].numpy()]
    return np.concatenate([(x*mask[...,None]).reshape(len(x),-1), mask, identity],axis=1), part['y'].numpy()[np.arange(len(x)),last]


def fit(x, y, weights):
    coef = np.zeros((y.shape[1],x.shape[1]))
    intercept = np.zeros(y.shape[1])
    constants = np.full(y.shape[1],np.nan)
    with warnings.catch_warnings():
        warnings.simplefilter('error',ConvergenceWarning)
        for k in range(y.shape[1]):
            if len(np.unique(y[:,k])) == 1:
                constants[k] = y[0,k]
                continue
            model = LogisticRegression(C=1.0,solver='liblinear',max_iter=1000,random_state=0)
            model.fit(x,y[:,k],sample_weight=weights)
            coef[k],intercept[k] = model.coef_[0],model.intercept_[0]
            print('Fitted order',k+1,'/',y.shape[1],flush=True)
    return coef,intercept,constants


def predict(x, coef, intercept, constants):
    probabilities = 1/(1+np.exp(-np.clip(x@coef.T+intercept,-40,40)))
    for k in np.flatnonzero(np.isfinite(constants)):
        probabilities[:,k] = constants[k]
    return probabilities


def self_check():
    import torch
    part={'x':torch.tensor([[[1.,2.],[3.,4.]]]),'mask':torch.tensor([[True,True]]),
          'commander':torch.tensor([0]),'y':torch.tensor([[[0.,1.],[1.,0.]]])}
    before,target=inputs(part,['a','b'])
    part['y'][0,1]=torch.tensor([0.,1.])
    after,changed=inputs(part,['a','b'])
    assert np.array_equal(before,after) and not np.array_equal(target,changed)
    x=np.array([[-2.],[-1.],[1.],[2.]])
    y=np.array([[0.,0.],[0.,0.],[1.,0.],[1.,0.]])
    p=predict(x,*fit(x,y,np.ones(4)))
    assert p[0,0]<0.5<p[-1,0] and np.all(p[:,1]==0)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out',type=Path,required=True)
    args=parser.parse_args()
    out=args.out
    out.mkdir(parents=True,exist_ok=True)
    assert not (out/'protocol.json').exists(), 'Use a fresh output directory'
    protocol=dict(task='next-decision order-type set',history='flattened full 12-step causal policy inputs plus mask',
                  identity='recorded true model, one-hot (same information as offline transformer identity embedding)',
                  estimator=dict(C=1.0,solver='liblinear',max_iter=1000,random_state=0,class_weight=None),
                  training_targets='last decision of each training window; transformer was supervised at every valid step',
                  weights='equal total weight per training commander-run',
                  thresholds='0.5, and per-type F1 thresholds from dev only using original grid',
                  evaluation='exploratory: historical test set was previously examined',
                  script_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
    (out/'protocol.json').write_text(json.dumps(protocol,indent=2)+'\n')
    self_check()
    reference=json.loads(REFERENCE.read_text())
    dataset,splits=practice.load_comparison(Path(reference['dataset']),Path(reference['plan']))
    partitions={name:dict(windows=len(rows),groups=len({r['group'] for r in rows}),runs=len({r['run_id'] for r in rows}),
                          labels=dict(Counter(r['label'] for r in rows))) for name,rows in splits.items()}
    assert partitions==reference['partitions']
    preprocessing={}
    data,commanders,order_types=practice.prepare_policy_inputs(dataset,splits,include_test=True,preprocessing=preprocessing)
    assert commanders==reference['commanders'] and order_types==reference['order_types']
    assert data['train']['x'].shape[1]==12
    # Check the actual encoder's causal boundary by changing only the final test order.
    import copy
    window=splits['test'][0]
    loader=practice.StructuredRecords(dataset['samples_by_id'])
    records={sid:copy.deepcopy(loader[sid]) for sid in window['sample_ids']}
    encoder=practice.StructuredEncoder()
    encoder.vocabs_=preprocessing['vocabulary']
    def causal(records):
        full,_=encoder.encode_windows([window],records)
        observed,_=encoder.encode_windows([window],practice.ObservationOnly(records))
        previous=np.zeros_like(full)
        previous[:,1:]=full[:,:-1]
        return np.concatenate([previous,observed],axis=-1)
    before=causal(records)
    last_record=records[window['sample_ids'][-1]]
    last_record['orders']=[] if last_record['orders'] else [{'type':order_types[0]}]
    assert np.array_equal(before,causal(records)), 'Current target orders leaked into inputs'
    x,y=inputs(data['train'],commanders)
    print('Training',x.shape,'targets',y.shape,flush=True)
    coef,intercept,constants=fit(x,y,practice.run_weights(splits['train']))
    dev_x,dev_y=inputs(data['dev'],commanders)
    dev_p=predict(dev_x,coef,intercept,constants)
    thresholds=practice.tune_thresholds(dev_p,dev_y)
    scores={}
    for split in ('dev','test'):
        part=data[split]
        xx,yy=inputs(part,commanders)
        probabilities=predict(xx,coef,intercept,constants)
        mask=part['mask'].numpy()
        last=mask.sum(1).astype(int)-1
        repeat=part['y'].numpy()[np.arange(len(xx)),np.maximum(last-1,0)]
        repeat_metrics=practice.policy_metrics(repeat,yy,order_types)
        old=reference['models']['predictor-seed0'][split]['repeat_last']
        for key in ('n','exact_set_match','micro_f1','macro_f1'):
            assert np.isclose(repeat_metrics[key],old[key]),(split,key)
        scores[split]=dict(model=practice.policy_metrics(probabilities,yy,order_types),
                           model_tuned=practice.policy_metrics(probabilities,yy,order_types,thresholds),
                           repeat_last=repeat_metrics)
        np.savez_compressed(out/(split+'-predictions.npz'),probabilities=probabilities,targets=yy,
                            window_ids=np.array([r['window_id'] for r in splits[split]]))
    np.savez_compressed(out/'model.npz',coef=coef,intercept=intercept,constants=constants,thresholds=thresholds)
    (out/'preprocessing.json').write_text(json.dumps(preprocessing,indent=2)+'\n')
    transformer={}
    for variant in ('model','model_tuned'):
        transformer[variant]={key:dict(mean=float(np.mean([s['test'][variant][key] for s in reference['models'].values()])),
                                     sd=float(np.std([s['test'][variant][key] for s in reference['models'].values()])))
                              for key in ('exact_set_match','micro_f1','macro_f1','log_loss')}
    report=dict(protocol=protocol,partitions=partitions,commanders=commanders,order_types=order_types,
                scores=scores,transformer_test_seed_mean=transformer,
                transformer_reference=str(REFERENCE),reference_sha256=hashlib.sha256(REFERENCE.read_bytes()).hexdigest(),
                baseline_reproduction_checks=True,
                constant_target_types=[order_types[k] for k in np.flatnonzero(np.isfinite(constants))])
    (out/'results.json').write_text(json.dumps(report,indent=2)+'\n')
    practice.print_policy_results(scores)
    print('Saved',out/'results.json',flush=True)


if __name__=='__main__':
    main()
