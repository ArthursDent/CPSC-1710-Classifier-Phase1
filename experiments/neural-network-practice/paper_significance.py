"""Group-clustered uncertainty and exact paired group-swap tests for paper rows."""
import argparse
import csv
import hashlib
import itertools
import json
from pathlib import Path

import numpy as np
from scipy.stats import permutation_test

ROOT=Path(__file__).resolve().parents[2]
FIGURES=ROOT/'output/pdf/experiment1-paper-figures-20261211'
N_BOOT=50000
SEED=20261211
METRICS=['exact_set_match','micro_f1','macro_f1']
MODEL_KEYS={'Majority baseline':'majority','Repeat-last baseline':'repeat','Logistic regression':'logistic',
            'Small transformer (4 heads)':'transformer','Structured attention (1 head)':'attention',
            'StarCraft-pretrained transformer (4 heads)':'sc2_pretrained',
            'Matched StarCraft scratch control':'scratch','Matched StarCraft predictor control':'sc2_control'}


def holm(values):
    values=np.asarray(values);order=np.argsort(values);adjusted=np.empty(len(values))
    adjusted[order]=np.minimum(1,np.maximum.accumulate(values[order]*np.arange(len(values),0,-1)))
    return adjusted


def classification_scores(sums):
    cm=sums.reshape(*sums.shape[:-1],4,4);support=cm.sum(-1)
    recall=np.diagonal(cm,axis1=-2,axis2=-1)/np.maximum(support,1)
    return (recall.sum(-1)/np.maximum((support>0).sum(-1),1))[...,None]


def policy_scores(sums):
    n,exact=sums[...,0],sums[...,1]
    tp,fp,fn=np.split(sums[...,2:],3,axis=-1)
    micro=2*tp.sum(-1)/np.maximum((2*tp+fp+fn).sum(-1),1)
    present=(tp+fn)>0
    macro=((2*tp/np.maximum(2*tp+fp+fn,1))*present).sum(-1)/np.maximum(present.sum(-1),1)
    return np.stack([exact/n,micro,macro],axis=-1)


def policy_stats(probabilities,targets):
    guess,actual=probabilities>=.5,targets>=.5
    return np.r_[len(targets),(guess==actual).all(1).sum(),(guess&actual).sum(0),
                 (guess&~actual).sum(0),(~guess&actual).sum(0)]


def class_stats(probabilities,targets):
    cm=np.zeros((4,4),dtype=np.int64)
    np.add.at(cm,(targets,probabilities.argmax(-1)),1)
    return cm.reshape(-1)


def recover_stats(directory,task,model,split,level,windows,groups):
    files=sorted(directory.glob(f'{task}-{model}-seed*-{split}.npz'))
    assert files,(task,model,split)
    result=[]
    for path in files:
        with np.load(path) as saved:
            probs,targets=saved['probabilities'],saved['targets']
            assert np.array_equal(saved['window_ids'],[w['window_id'] for w in windows])
            if level=='run':
                ids=sorted({w['run_id'] for w in windows});lookup={w['run_id']:w for w in windows}
                indices={run:np.array([i for i,w in enumerate(windows) if w['run_id']==run]) for run in ids}
                probs=np.stack([probs[indices[run]].mean(0) for run in ids])
                targets=np.array([targets[indices[run][0]] for run in ids])
                rows=[lookup[run] for run in ids]
            else:rows=windows
            ix=[np.array([i for i,w in enumerate(rows) if w['group']==group]) for group in groups]
            fn=class_stats if task=='classification' else policy_stats
            result.append(np.stack([fn(probs[i],targets[i]) for i in ix]))
    return np.array(result)


def pair_test(a,b,score):
    """Swap whole group contributions, using the same swap for every training seed."""
    n=max(len(a),len(b));assert len(a) in (1,n) and len(b) in (1,n)
    if len(a)==1:a=np.repeat(a,n,axis=0)
    if len(b)==1:b=np.repeat(b,n,axis=0)
    observed=score(a.sum(1)).mean(0)-score(b.sum(1)).mean(0)
    permutations=[]
    for bits in itertools.product([False,True],repeat=a.shape[1]):
        swap=np.array(bits)[None,:,None]
        aa=np.where(swap,b,a);bb=np.where(swap,a,b)
        permutations.append(score(aa.sum(1)).mean(0)-score(bb.sum(1)).mean(0))
    permutations=np.array(permutations)
    p=(np.abs(permutations)>=np.abs(observed)[None]-1e-12).mean(0)
    return observed,p


def self_check():
    assert np.allclose(holm([.01,.04,.03]),[.03,.06,.06])
    x,y=np.ones(6),np.zeros(6)
    scipy_p=permutation_test((x,y),lambda a,b:np.mean(a)-np.mean(b),
                            permutation_type='samples',n_resamples=np.inf,alternative='two-sided').pvalue
    score=lambda sums:sums
    a=np.ones((1,6,1));b=np.zeros_like(a)
    _,ours=pair_test(a,b,score)
    assert np.isclose(ours[0],scipy_p) and scipy_p==.03125
    assert pair_test(a,a,score)[1][0]==1
    # Known confusion and multi-label metrics, independent of production metric helpers.
    assert np.allclose(classification_scores(np.eye(4).reshape(1,-1)),1)
    assert np.allclose(policy_scores(policy_stats(np.array([[1,0],[0,1]]),np.array([[1,0],[0,1]]))),[1,1,1])


def write_csv(path,rows):
    fields=list(dict.fromkeys(k for row in rows for k in row))
    with path.open('w',newline='',encoding='utf-8') as f:
        writer=csv.DictWriter(f,fieldnames=fields);writer.writeheader();writer.writerows(rows)


def fmt(x):return f'{100*x:.2f}'


def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--out',type=Path,required=True)
    args=parser.parse_args();out=args.out
    assert json.loads((out/'recovery-complete.json').read_text())['all_historical_scores_reproduced']
    self_check()
    windows=json.loads((out/'windows.json').read_text())
    figure_rows=list(csv.DictReader((FIGURES/'figure-data.csv').open()))
    rng=np.random.default_rng(SEED)
    groups={s:sorted({w['group'] for w in windows[s]}) for s in ('dev','test')}
    assert all(len(v)==6 for v in groups.values())
    counts={s:rng.multinomial(6,np.full(6,1/6),size=N_BOOT) for s in ('dev','test')}
    cache={}
    def bundle(task,model,split,level):
        key=(task,model,split,level)
        if key not in cache:
            stats=recover_stats(out,task,model,split,level,windows[split],groups[split])
            score=classification_scores if task=='classification' else policy_scores
            point=score(stats.sum(1)).mean(0)
            samples=score(np.einsum('bg,sgk->bsk',counts[split],stats)).mean(1)
            cache[key]=(stats,score,point,samples)
        return cache[key]
    intervals=[]
    for row in figure_rows:
        task,model,split,level=row['figure'],MODEL_KEYS[row['model']],row['split'],row['level']
        record={k:row[k] for k in ('figure','split','model','level','metric')}
        if not row['mean']:
            intervals.append({**record,'status':'unavailable','estimate':None,'ci95_low':None,'ci95_high':None,'n_groups':6,'seeds':0})
            continue
        stats,score,point,draws=bundle(task,model,split,level)
        j=0 if task=='classification' else METRICS.index(row['metric'])
        assert np.isclose(point[j],float(row['mean']),rtol=0,atol=5.01e-5),(record,point[j],row['mean'])
        lo,hi=np.quantile(draws[:,j],[.025,.975])
        intervals.append({**record,'status':'available','estimate':float(point[j]),'ci95_low':float(lo),'ci95_high':float(hi),
                          'n_groups':6,'seeds':len(stats),'figure_estimate':float(row['mean'])})
    # Matched controls are supplemental: they isolate pretraining more faithfully than cross-study bars.
    for task,model,label,split,level in [
        ('classification','scratch','Matched StarCraft scratch control','test','window'),
        ('classification','scratch','Matched StarCraft scratch control','test','run'),
        ('prediction','sc2_control','Matched StarCraft predictor control','dev','window')]:
        stats,score,point,draws=bundle(task,model,split,level)
        for j,metric in enumerate(['balanced_accuracy'] if task=='classification' else METRICS):
            lo,hi=np.quantile(draws[:,j],[.025,.975])
            intervals.append(dict(figure=task,split=split,model=label,level=level,metric=metric,status='supplemental control',
                estimate=float(point[j]),ci95_low=float(lo),ci95_high=float(hi),n_groups=6,seeds=len(stats)))
    tests=[]
    label_for={v:k for k,v in MODEL_KEYS.items()}
    panels=[('classification','test','window',['majority','logistic','transformer','attention','sc2_pretrained']),
            ('classification','test','run',['majority','logistic','transformer','attention','sc2_pretrained']),
            ('prediction','test','window',['repeat','logistic','transformer']),
            ('prediction','dev','window',['repeat','logistic','transformer','sc2_pretrained'])]
    def contrast(task,split,level,model,reference,family,kind):
        a,score,point,drawa=bundle(task,model,split,level);b,_,pointb,drawb=bundle(task,reference,split,level)
        delta,p=pair_test(a,b,score)
        for j,metric in enumerate(['balanced_accuracy'] if task=='classification' else METRICS):
            lo,hi=np.quantile(drawa[:,j]-drawb[:,j],[.025,.975])
            tests.append(dict(figure=task,split=split,level=level,metric=metric,model=label_for[model],reference=label_for[reference],
                comparison=kind,family=family,delta=float(delta[j]),delta_ci95_low=float(lo),delta_ci95_high=float(hi),
                p_raw=float(p[j]),n_groups=6,permutations=64))
    for task,split,level,models in panels:
        family=f'{task}-{split}-{level}'
        for i,model in enumerate(models):
            for reference in models[:i]:
                contrast(task,split,level,model,reference,family,'pairwise plotted models')
    contrast('classification','test','window','sc2_pretrained','scratch','matched-pretraining','matched pretraining effect')
    contrast('classification','test','run','sc2_pretrained','scratch','matched-pretraining','matched pretraining effect')
    contrast('prediction','dev','window','sc2_pretrained','sc2_control','matched-pretraining','matched pretraining effect')
    for family in sorted({t['family'] for t in tests}):
        rows=[t for t in tests if t['family']==family]
        for row,adjusted in zip(rows,holm([t['p_raw'] for t in rows])):row['p_holm_panel']=float(adjusted)
    for row,adjusted in zip(tests,holm([t['p_raw'] for t in tests])):
        row['p_holm_all']=float(adjusted);row['significant_holm_all_005']=bool(adjusted<.05)
    write_csv(out/'confidence-intervals.csv',intervals);write_csv(out/'paired-tests.csv',tests)
    results=dict(method=dict(confidence='Pointwise 95% percentile bootstrap; resample six whole matched groups with replacement; same draws for all models and seeds',
        bootstrap_draws=N_BOOT,seed=SEED,statistic='Mean of per-training-seed metrics; training seeds fixed, not independent matches',
        significance='Exact two-sided paired group-swap randomization test under exchangeability of the two model outputs within a whole group; same swap for all seeds',
        exact_permutations=64,minimum_two_sided_p=.03125,multiplicity='Holm within each figure panel and Holm over all 52 contrasts; matched pretraining contrasts form a supplemental panel',
        limitations='Only six independent clusters per partition; bootstrap coverage is approximate. Conditional on fitted models and original development selection. Previously examined historical test. Development inference is descriptive and selection-biased. No new-model or live-play generalization claim.'),
        intervals=intervals,comparisons=tests,source_figure_data_sha256=hashlib.sha256((FIGURES/'figure-data.csv').read_bytes()).hexdigest(),
        analysis_script_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),checks=dict(metric_rows_match_figures=True,
        original_confusion_matrices_and_scores_reproduced=True,identical_model_p_one=True,six_positive_groups_p_matches_scipy=True,holm_known_case=True))
    assert len(figure_rows)==40 and len(intervals)==45 and len(tests)==52
    assert sum(r['status']=='unavailable' for r in intervals)==9
    (out/'statistics.json').write_text(json.dumps(results,indent=2)+'\n')
    lines=['# Experiment 1: confidence intervals and significance', '',
        'Figures are unchanged. This report covers every numerical row in the classifier and predictor figures; the two architecture diagrams do not have numerical estimates to test.', '',
        '95% confidence intervals resample whole matched scenario-seed groups, keeping all AI identities, sides, runs and overlapping windows together. There are six groups per evaluation partition. Training-seed metrics are averaged inside each resample; training seeds are held fixed. These are pointwise percentile intervals from 50,000 draws, not simultaneous intervals or training-seed SD whiskers.', '',
        'All pairwise comparisons within each numerical figure panel use exact two-sided group-swap tests, recomputing the plotted metric after swapping each entire group. All 64 swaps are enumerated. The null assumes exchangeability of the paired model outputs within groups; it is stronger than simply equal aggregate performance. The minimum attainable two-sided p-value is 0.03125. Raw p-values, within-panel Holm values and global Holm values across all 52 contrasts are provided. Baselines are references, so a baseline-versus-itself significance test is not meaningful.', '',
        'With this six-group exact test, Holm correction over 52 contrasts cannot reject any comparison even at the minimum possible raw p-value (52 x 0.03125 > 1). All global adjusted p-values are therefore 1.0000 by the resolution of this procedure, not evidence that the models have no predictive ability. The CSV also provides within-panel adjustments. A confirmatory family would need more independent groups or a much smaller, prospectively specified set of hypotheses. The majority-class baseline has exactly 25% balanced accuracy whenever all four classes are represented, explaining its degenerate interval.', '',
        'Historical predictions were recovered from checkpoints or fixed-setting reproductions. All historical confusion matrices and reported scores matched before analysis. Classification estimates below use unrounded confusion-matrix counts, so they can differ from four-decimal historical means by less than 0.005 percentage points.', '',
        '## Per-row estimates and 95% intervals', '', '| Task / split | Model | Level / metric | Estimate (%) | 95% CI (%) |', '|---|---|---|---:|---:|']
    for r in intervals:
        estimate='Unavailable' if r['estimate'] is None else fmt(r['estimate'])
        ci='' if r['estimate'] is None else f"[{fmt(r['ci95_low'])}, {fmt(r['ci95_high'])}]"
        lines.append(f"| {r['figure']} / {r['split']} | {r['model']} | {r['level']} / {r['metric']} | {estimate} | {ci} |")
    lines+=['','## Comparisons against the plotted baseline','','Positive differences favor the listed model. Differences are percentage points. Intervals are pointwise and need not agree with a multiplicity-adjusted hypothesis test.','',
        '| Task / split / level | Model | Metric | Difference [95% CI] | Raw p | Holm (panel) | Holm (all) |',
        '|---|---|---|---:|---:|---:|---:|']
    for r in tests:
        if r['reference'] not in ('Majority baseline','Repeat-last baseline'):continue
        diff=f"{fmt(r['delta'])} [{fmt(r['delta_ci95_low'])}, {fmt(r['delta_ci95_high'])}]"
        lines.append(f"| {r['figure']} / {r['split']} / {r['level']} | {r['model']} | {r['metric']} | {diff} | {r['p_raw']:.5f} | {r['p_holm_panel']:.4f} | {r['p_holm_all']:.4f} |")
    lines+=['','## Controlled pretraining comparisons','','These compare StarCraft pretraining with its own matched scratch control; comparing the original transformer bar with the pretraining bar also changes initialization, and for policy prediction changes coarse-action inputs.','',
        '| Task / split / level | Metric | Pretrained minus matched scratch [95% CI], pp | Raw p | Holm (all) |', '|---|---|---:|---:|---:|']
    for r in tests:
        if r['comparison']!='matched pretraining effect':continue
        diff=f"{fmt(r['delta'])} [{fmt(r['delta_ci95_low'])}, {fmt(r['delta_ci95_high'])}]"
        lines.append(f"| {r['figure']} / {r['split']} / {r['level']} | {r['metric']} | {diff} | {r['p_raw']:.5f} | {r['p_holm_all']:.4f} |")
    lines+=['','## Interpretation and limits','',
        f"{sum(t['significant_holm_all_005'] for t in tests)} of {len(tests)} comparisons survive global Holm correction at 0.05. A non-significant result does not show that models are equivalent; six clusters provide low power and coarse exact p-values. Several large classification gains can have narrow empirical intervals yet fail multiplicity-adjusted tests because the group-swap distribution has only 64 points.", '',
        'The test was previously examined, and the comparisons are retrospective. Development scores also informed model selection. Treat all tests as exploratory; development p-values are descriptive rather than confirmatory. Cluster-bootstrap intervals with six groups are approximate and do not include uncertainty from retraining on a new training dataset, model/epoch selection, or unseen AI models.', '',
        'No structured-attention policy experiment or StarCraft predictor test evaluation was added. Their numerical rows remain unavailable. No figure, historical result, recording, frozen experiment, or live network was modified.', '',
        '## Files','', '`confidence-intervals.csv`: every plotted estimate, missing row and supplemental matched control. `paired-tests.csv`: every pairwise contrast, interval, raw p and both Holm adjustments. `statistics.json`: complete machine-readable methods, outputs and checks. `recovery-protocol.json`: hashed sources and reproduction rules. Individual NPZ files preserve aligned probabilities and targets.', '',
        '## Methods references','',
        '- [SciPy paired permutation-test documentation](https://docs.scipy.org/doc/scipy/reference/generated/scipy.stats.permutation_test.html): paired within-pair swaps, exact enumeration and two-sided tests.',
        '- [statsmodels multiplicity documentation](https://www.statsmodels.org/stable/generated/statsmodels.stats.multitest.multipletests.html): Holm correction.', '']
    (out/'report.md').write_text('\n'.join(lines),encoding='utf-8')
    print('Saved',out/'report.md',';',len(intervals),'interval rows and',len(tests),'contrasts',flush=True)


if __name__=='__main__':main()
