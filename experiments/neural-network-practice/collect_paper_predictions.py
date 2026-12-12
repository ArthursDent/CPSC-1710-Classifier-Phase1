"""Recover paired historical predictions, accepting only score-matched reproductions."""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
import torch
from sklearn.preprocessing import StandardScaler
from threadpoolctl import threadpool_limits

import neural_network_practice_codex as p
import sc2_classifier as sc
import validate_classifiers as v

ROOT=Path(__file__).resolve().parents[2]
HIST=Path('C:/dev/neural-network-practice')


def read(path):
    return json.loads(Path(path).read_text())


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def encode_once(dataset,splits,order_types,out):
    """Cache per-record vectors; only time-from-window-start/previous-time vary by window."""
    meta=read(ROOT/'outputs/identity-ablation-20261211/preprocessing.json')
    classifier_meta=read(ROOT/'assets/commander_networks/identity.json')
    assert meta['vocabulary']==classifier_meta['vocabulary']
    encoder=p.StructuredEncoder();encoder.vocabs_=meta['vocabulary']
    ids=sorted({sid for rows in splits.values() for w in rows for sid in w['sample_ids']})
    records=p.StructuredRecords(dataset['samples_by_id'])
    full,observed,targets={},{},{}
    for i,sid in enumerate(ids):
        rec=records[sid]
        full[sid]=encoder.encode_step(rec)
        observed[sid]=encoder.encode_step({**rec,'orders':[]})
        targets[sid]=np.array([any(o.get('type')==k for o in rec['orders']) for k in order_types],dtype=np.float32)
        if (i+1)%3000==0:print('Encoded',i+1,'/',len(ids),'records',flush=True)
    raw={}
    for name,rows in splits.items():
        xx,oo,yy=[],[],[]
        for w in rows:
            a=np.stack([full[sid] for sid in w['sample_ids']]);b=np.stack([observed[sid] for sid in w['sample_ids']])
            times=w['times_s'];a[:,1]=a[:,0]-times[0];b[:,1]=b[:,0]-times[0]
            a[0,2]=0;b[0,2]=0;a[1:,2]=a[1:,0]-np.array(times[:-1]);b[1:,2]=b[1:,0]-np.array(times[:-1])
            xx.append(a);oo.append(b);yy.append(np.stack([targets[sid] for sid in w['sample_ids']]))
        raw[name]=dict(full=np.stack(xx),observed=np.stack(oo),targets=np.stack(yy))
        # Verify the optimized path against the unmodified encoder, including variable time features.
        selected=[rows[i] for i in np.linspace(0,len(rows)-1,8,dtype=int)]
        expected,_=encoder.encode_windows(selected,records)
        expected_o,_=encoder.encode_windows(selected,p.ObservationOnly(records))
        ix=np.linspace(0,len(rows)-1,8,dtype=int)
        assert np.array_equal(raw[name]['full'][ix],expected)
        assert np.array_equal(raw[name]['observed'][ix],expected_o)
        np.savez_compressed(out/f'encoded-{name}.npz',**raw[name])
        print('Prepared',name,len(rows),'windows',flush=True)
    p.StructuredRecords.__getitem__.cache_clear()
    return raw


def classifier_check(probabilities,part,classes,expected):
    actual=p.evaluate(probabilities,part,classes)
    for level in ('window','run'):
        for key in ('confusion_matrix','balanced_accuracy','accuracy','macro_f1'):
            assert actual[level][key]==expected[level][key],(level,key,actual[level][key],expected[level][key])


def save_classifier(out,name,seed,split,probabilities,part,classes,expected):
    classifier_check(probabilities,part,classes,expected)
    np.savez_compressed(out/f'classification-{name}-seed{seed}-{split}.npz',probabilities=probabilities,
        targets=part['y'],window_ids=np.array([w['window_id'] for w in part['windows']]))
    print('MATCH classification',name,seed,split,flush=True)


def policy_check(probabilities,targets,types,expected):
    actual=p.policy_metrics(probabilities,targets,types)
    for metric in ('n','exact_set_match','micro_f1','macro_f1','log_loss'):
        assert np.isclose(actual[metric],expected[metric],rtol=0,atol=2e-7),(metric,actual[metric],expected[metric])


def save_policy(out,name,seed,split,probabilities,targets,types,expected,windows):
    policy_check(probabilities,targets,types,expected)
    np.savez_compressed(out/f'prediction-{name}-seed{seed}-{split}.npz',probabilities=probabilities,
        targets=targets,window_ids=np.array([w['window_id'] for w in windows]))
    print('MATCH prediction',name,seed,split,flush=True)


def inference(model,part):
    model.eval()
    with torch.inference_mode():
        return torch.cat([model(part['sequence'][ix],part['mask'][ix]).softmax(-1)
                          for ix in torch.arange(len(part['y'])).split(128)]).numpy()


def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--out',type=Path,required=True)
    args=parser.parse_args();out=args.out;out.mkdir(parents=True,exist_ok=True)
    torch.set_num_threads(4)
    original=read(HIST/'w12-test-predictor-results.json')
    reports={name:read(HIST/f'w12-test-{name}-results.json') for name in ('logistic','transformer','structured-attention')}
    sc_test=read(ROOT/'outputs/sc2-classifier-20261207/test-results.json')
    sc_dev=read(ROOT/'outputs/sc2-classifier-20261207/results.json')
    sc_policy=read(HIST/'w12-predictor-sc2-s3-results.json')
    sources=[Path(__file__),Path(p.__file__),Path(sc.__file__),Path(v.__file__),HIST/'w12-test-predictor-results.json',
             HIST/'w12-test-logistic-results.json',HIST/'w12-test-transformer-results.json',HIST/'w12-test-structured-attention-results.json',
             HIST/'w12-predictor-sc2-s3-results.json',ROOT/'outputs/sc2-classifier-20261207/results.json',
             ROOT/'outputs/sc2-classifier-20261207/test-results.json',Path(original['plan']),
             Path(original['dataset'])/'dataset.json',Path(original['dataset'])/'index.jsonl',Path(original['dataset'])/'windows.jsonl']
    hashes={str(f):digest(f) for f in sources}
    protocol=dict(task='Recovery of paired predictions for published Experiment 1 rows',
        acceptance='All confusion matrices and classification scores identical; policy scores within 2e-7',
        reproduction='Original fixed settings only; no search, new arms or new collection',
        optimized_encoding='Per-record features cached once; two window-relative time columns restored; equality checked against original encoder',sources=hashes)
    if (out/'recovery-protocol.json').exists():assert read(out/'recovery-protocol.json')['sources']==hashes
    else:(out/'recovery-protocol.json').write_text(json.dumps(protocol,indent=2)+'\n')
    dataset,splits=p.load_comparison(Path(original['dataset']),Path(original['plan']))
    types=original['order_types'];classes=original['commanders']
    (out/'windows.json').write_text(json.dumps({s:[{k:w[k] for k in ('window_id','run_id','group','label')} for w in ws] for s,ws in splits.items()})+'\n')
    (out/'labels.json').write_text(json.dumps(dict(classes=classes,order_types=types))+'\n')
    if all((out/f'encoded-{s}.npz').exists() for s in splits):
        raw={s:dict(np.load(out/f'encoded-{s}.npz')) for s in splits}
    else:raw=encode_once(dataset,splits,types,out)
    scaler=StandardScaler().fit(raw['train']['full'].reshape(-1,raw['train']['full'].shape[-1]))
    data={}
    for s,rows in splits.items():
        shape=raw[s]['full'].shape
        data[s]=dict(sequence=torch.tensor(scaler.transform(raw[s]['full'].reshape(-1,shape[-1])).reshape(shape),dtype=torch.float32),
                     mask=torch.ones(shape[:2],dtype=torch.bool),y=np.array([classes.index(w['label']) for w in rows]),windows=rows)
    baseline={w['window_id']:w for w in dataset['baseline_rows']};cols=dataset['feature_columns']
    bx={s:np.array([[float(baseline[w['window_id']][k]) for k in cols] for w in rows]) for s,rows in splits.items()}
    bs=StandardScaler().fit(bx['train'])
    for s in splits:data[s]['baseline']=bs.transform(bx[s])
    # Refit only when the original historical artifact did not save individual predictions.
    if not (out/'classification-logistic-seed0-test.npz').exists():
        model=p.train_basic_logistic_regression(data)
        for s in ('dev','test'):
            ref=reports['logistic']['models']['logistic'][s]
            save_classifier(out,'logistic',0,s,model.predict_proba(data[s]['baseline']),data[s],classes,ref['model'])
            majority=np.bincount(data['train']['y'],weights=p.run_weights(splits['train'])).argmax()
            probabilities=np.zeros((len(data[s]['y']),len(classes)));probabilities[:,majority]=1
            save_classifier(out,'majority',0,s,probabilities,data[s],classes,ref['majority_baseline'])
    for seed in range(3):
        if not (out/f'classification-transformer-seed{seed}-test.npz').exists():
            print('Reproducing original classifier seed',seed,flush=True)
            model=p.train_small_transformer(data,classes,epochs=10,batch_size=64,seed=seed)
            torch.save(model.state_dict(),out/f'classifier-transformer-seed{seed}.pt')
            for s in ('dev','test'):
                save_classifier(out,'transformer',seed,s,inference(model,data[s]),data[s],classes,reports['transformer']['models'][f'transformer-seed{seed}'][s]['model'])
    pure_scaler=v.StandardScaler().fit(raw['train']['full'].reshape(-1,raw['train']['full'].shape[-1]))
    normalized={s:pure_scaler.transform(a['full'].reshape(-1,a['full'].shape[-1])).reshape(a['full'].shape) for s,a in raw.items()}
    for seed in range(3):
        if not (out/f'classification-attention-seed{seed}-test.npz').exists():
            print('Reproducing original single-head attention seed',seed,flush=True)
            model=v.CausalSelfAttentionClassifier(normalized['train'].shape[-1],len(classes),d_model=24,seed=42+seed)
            model.fit(normalized['train'],np.ones(normalized['train'].shape[:2]),data['train']['y'],p.run_weights(splits['train']))
            np.savez_compressed(out/f'classifier-attention-seed{seed}.npz',**model.params)
            for s in ('dev','test'):
                probs=model.predict_proba(normalized[s],np.ones(normalized[s].shape[:2]))
                save_classifier(out,'attention',seed,s,probs,data[s],classes,reports['structured-attention']['models'][f'seed{seed}'][s])
    # Frozen StarCraft classification checkpoints, including their matched scratch controls.
    with np.load(ROOT/'outputs/sc2-classifier-20261207/scaler.npz') as saved:
        assert np.array_equal(scaler.mean_,saved['mean']) and np.array_equal(scaler.scale_,saved['scale'])
    for arm in ('scratch','sc2_pretrained'):
        for seed in range(3):
            for s in ('dev','test'):
                if (out/f'classification-{arm}-seed{seed}-{s}.npz').exists():continue
                saved=torch.load(ROOT/f'outputs/sc2-classifier-20261207/{arm}-seed{seed}.pt',weights_only=True,map_location='cpu')
                model=sc.TransferClassifier(saved['input_dim'],len(classes),saved['max_steps'],saved['sc2_dim']);model.load_state_dict(saved['state_dict'])
                expected=sc_test['models'][f'{arm}-seed{seed}'] if s=='test' else sc_dev['models'][f'{arm}-seed{seed}']['dev']
                save_classifier(out,arm,seed,s,inference(model,data[s]),data[s],classes,expected)
    # Reconstruct original causal policy inputs and verify the saved normalization.
    policy={}
    preprocessing=read(ROOT/'outputs/identity-ablation-20261211/preprocessing.json')
    for s,rows in splits.items():
        previous=np.zeros_like(raw[s]['full']);previous[:,1:]=raw[s]['full'][:,:-1]
        x=np.concatenate([previous,raw[s]['observed']],-1)
        x=(x-np.array(preprocessing['mean']))/np.array(preprocessing['scale'])
        policy[s]=dict(x=torch.tensor(x,dtype=torch.float32),y=torch.tensor(raw[s]['targets']),mask=data[s]['mask'],
                       commander=torch.tensor(data[s]['y']),windows=rows)
    for s in ('dev','test'):
        targets=raw[s]['targets'][:,-1]
        with np.load(ROOT/f'outputs/logistic-next-decision-20261210/{s}-predictions.npz') as saved:
            assert np.array_equal(saved['window_ids'],np.array([w['window_id'] for w in splits[s]]))
            assert np.array_equal(saved['targets'],targets)
            ref=read(ROOT/'outputs/logistic-next-decision-20261210/results.json')['scores'][s]['model']
            save_policy(out,'logistic',0,s,saved['probabilities'],targets,types,ref,splits[s])
        save_policy(out,'repeat',0,s,raw[s]['targets'][:,-2],targets,types,original['models']['predictor-seed0'][s]['repeat_last'],splits[s])
    for seed in range(3):
        saved=torch.load(ROOT/f'outputs/identity-ablation-20261211/transformer-true-seed{seed}.pt',weights_only=True,map_location='cpu')
        model=p.PolicyTransformer(policy['train']['x'].shape[-1],len(classes),len(types),12);model.load_state_dict(saved['state_dict'])
        for s in ('dev','test'):
            probabilities,targets,*_=p.last_step(model,policy[s])
            save_policy(out,'transformer',seed,s,probabilities,targets,types,original['models'][f'predictor-seed{seed}'][s]['model'],splits[s])
    del normalized,data
    # Reproduce the unsaved StarCraft predictor with the exact historical inputs/settings.
    p.add_coarse_previous(policy,types)
    source=p.load_sc2(Path(sc_policy['sc2']))
    for arm,kind,pretrain in [('sc2_control','predictor',0),('sc2_pretrained','pretrained',5)]:
        for seed in range(3):
            if (out/f'prediction-{arm}-seed{seed}-dev.npz').exists():continue
            print('Reproducing historical SC2 predictor',arm,seed,flush=True)
            model=p.train_policy(policy,classes,types,epochs=30,batch_size=64,seed=seed,sc2=source,sc2_epochs=pretrain)
            torch.save(model.state_dict(),out/f'policy-{arm}-seed{seed}.pt')
            probabilities,targets,*_=p.last_step(model,policy['dev'])
            save_policy(out,arm,seed,'dev',probabilities,targets,types,sc_policy['models'][f'{kind}-seed{seed}']['dev']['model'],splits['dev'])
    assert {str(f):digest(f) for f in sources}==hashes
    (out/'recovery-complete.json').write_text(json.dumps(dict(all_historical_scores_reproduced=True,source_hashes_unchanged=True,
        note='Raw predictions recovered for available figure rows and matched StarCraft controls; historical result files untouched.'),indent=2)+'\n')
    print('Recovery complete',out,flush=True)


if __name__=='__main__':
    with threadpool_limits(limits=4):main()
