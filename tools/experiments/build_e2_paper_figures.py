"""Source-linked E2 paper figures. No fitting, inference, or new hypothesis tests."""
import csv
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import zipfile

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.backends.backend_pdf import PdfPages
from matplotlib.colors import LinearSegmentedColormap
from matplotlib.lines import Line2D
from matplotlib.ticker import PercentFormatter
from matplotlib.text import Text
import numpy as np

ROOT = next(parent for parent in Path(__file__).resolve().parents if (parent / 'planning/M1.md').is_file())
OUT = ROOT / 'outputs/experiment2-paper-figures-20261212'
CLS = ROOT / 'outputs/e2-model-identity-20261212'
PRED = ROOT / 'outputs/e2-identity-prediction-20261212'
INK, MUTED = '#192b3b', '#526575'
BLUE, TEAL, GRAY, PURPLE = '#0072B2', '#009E73', '#7f8790', '#8b65a8'
FROZEN = ROOT / 'outputs/increase-n-execution-20261212/e2-freeze/freeze.json'
SOURCES, ROWS, FIGURES, CAPTIONS = {}, [], [], []
NAMES = ['GPT-OSS', 'GLM', 'DeepSeek', 'Gemma']

plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 8.5,
    'axes.titlesize': 9, 'axes.labelsize': 8.5, 'xtick.labelsize': 8,
    'ytick.labelsize': 8.5, 'pdf.fonttype': 42, 'ps.fonttype': 42,
    'svg.fonttype': 'none', 'axes.spines.top': False, 'axes.spines.right': False,
    'axes.edgecolor': '#b3bbc2', 'text.color': INK, 'axes.labelcolor': INK,
    'xtick.color': MUTED, 'ytick.color': INK, 'savefig.facecolor': 'white'})


def sha(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def pp(x):
    return f'{100*x:.2f}'.replace('-', '\u2212')


def holm_decision(tests):
    names = {'repeat': 'inferred identity versus persistence', 'transfer_none': 'inferred identity versus no identity'}
    passed = [names[k] for k, v in tests.items() if v['p_holm'] < .05]
    return f"Passing familywise \u03b1=0.05: {' and '.join(passed)}." if passed else 'Neither primary contrast passes familywise \u03b1=0.05.'


def read(path):
    SOURCES[str(path)] = sha(path)
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def verify():
    original = read(FROZEN)
    for path, digest in {**original['sources_sha256'], **original['artifacts_sha256']}.items():
        assert sha(path) == digest, path
    for directory in [CLS, PRED]:
        assert read(directory / 'verification.json')['passed']
        for path, digest in read(directory / 'seal.json')['hashes'].items():
            assert sha(path) == digest, path
    return 278


def bootstrap(values):
    values = np.asarray(values, dtype=float)
    rng = np.random.default_rng(20261212)
    sampled = values[rng.integers(0, len(values), size=(50000, len(values)))].mean(1)
    return np.quantile(sampled, [.025, .975])


def row(**values):
    ROWS.append(values)


def heading(fig, title, subtitle):
    fig.text(.035, .965, title, fontsize=12, fontweight='bold', va='top')
    fig.text(.035, .907, subtitle, fontsize=8, color=MUTED, va='top')


def footer(fig, text, y=.025):
    fig.text(.035, y, text, fontsize=6.8, color=MUTED, va='bottom')


def export(fig, name, caption):
    for extension in ['pdf', 'svg', 'png']:
        fig.savefig(OUT / f'{name}.{extension}', dpi=600)
    FIGURES.append((name, fig))
    CAPTIONS.append((name, caption))


def accuracy_axis(ax, maximum=100):
    ax.set_xlim(0, maximum)
    ax.xaxis.set_major_formatter(PercentFormatter(100, decimals=0))
    ax.xaxis.grid(True, color='#e5e9ed', linewidth=.6, zorder=0)
    ax.set_axisbelow(True)
    ax.tick_params(axis='y', length=0)
    ax.spines['left'].set_visible(False)


def estimate(ax, values, y, color, marker='o', ci=None, points=True):
    values = np.asarray(values) * 100
    mean = float(values.mean())
    interval = bootstrap(values / 100) * 100 if ci is None else np.asarray(ci) * 100
    if points:
        jitter = np.linspace(-.09, .09, len(values))
        ax.scatter(values, y + jitter, s=9, c=color, alpha=.22, edgecolors='none', zorder=2)
    ax.errorbar(mean, y, xerr=[[mean - interval[0]], [interval[1] - mean]],
                fmt=marker, color=color, markersize=5, capsize=2.5, linewidth=1.35,
                markeredgecolor=color, markerfacecolor='white' if marker == '^' else color, zorder=4)
    return mean / 100, interval / 100


def classification(result):
    fig, axes = plt.subplots(1, 2, figsize=(7.2, 3.85), gridspec_kw={'width_ratios': [1, 1.3]})
    fig.subplots_adjust(left=.17, right=.92, bottom=.235, top=.785, wspace=.52)
    heading(fig, 'Model identification from gameplay history',
            'Four fixed model identities | 8 complete scenario groups | 64 runs | Mean of 3 training seeds')
    ax = axes[0]
    for variant, label, y, color in [('scratch', 'E2 only', 1, BLUE), ('transfer', 'E1 pre-trained', 0, TEAL)]:
        report = result['classification'][variant]
        values = list(report['per_group'].values())
        mean, interval = estimate(ax, values, y, color, ci=report['CI95_pointwise'])
        assert np.isclose(mean, report['equal_group_accuracy'])
        ax.text(99, y + .24, f'{mean*100:.2f}%', fontsize=8, ha='right', color=color, fontweight='bold')
        row(figure='01', panel='a', series=variant, metric='equal_group_accuracy', value=mean,
            ci_lower=interval[0], ci_upper=interval[1], p_holm=result['above_chance_tests'][variant]['p_holm'])
        for group, value in report['per_group'].items():
            row(figure='01', panel='a', series=variant, group=group, metric='group_accuracy', value=value)
    ax.axvline(25, color=GRAY, linestyle='--', linewidth=1)
    ax.text(25, .5, '25% chance', rotation=90, ha='right', va='center', fontsize=7, color=MUTED,
            bbox={'facecolor': 'white', 'edgecolor': 'none', 'pad': 1})
    ax.set(yticks=[1, 0], yticklabels=['E2 only', 'E1 pre-trained'], ylim=(-.48, 1.58), xlabel='Balanced accuracy (%)')
    accuracy_axis(ax)
    ax.set_xticks([0, 25, 50, 75, 100])
    ax.set_title('a  Held-out accuracy', loc='left', pad=12, fontweight='bold')
    ax.text(0, -.24, 'Each versus chance: Holm p = 0.00001\nMonte Carlo resolution; no seed selection',
            transform=ax.transAxes, fontsize=6.6, color=MUTED, va='top')
    ax = axes[1]
    matrix = np.array(result['classification']['transfer']['equal_group_confusion_probabilities']) * 100
    assert np.allclose(matrix.sum(1), 100)
    im = ax.imshow(matrix, vmin=0, vmax=100, cmap='Blues')
    for i in range(4):
        for j in range(4):
            ax.text(j, i, f'{matrix[i,j]:.1f}', ha='center', va='center', fontsize=8,
                    color='white' if matrix[i,j] >= 60 else INK,
                    fontweight='bold' if i == j else 'normal')
            row(figure='01', panel='b', series='transfer', model=NAMES[i], predicted_model=NAMES[j],
                metric='row_normalized_confusion', value=matrix[i,j]/100)
    ax.set(xticks=range(4), xticklabels=NAMES, yticks=range(4), yticklabels=NAMES,
           xlabel='Predicted model', ylabel='Actual model')
    ax.tick_params(length=0, labelsize=7.5)
    plt.setp(ax.get_xticklabels(), rotation=35, ha='right', rotation_mode='anchor')
    ax.set_title('b  E1-pre-trained confusion matrix', loc='left', pad=12, fontweight='bold', fontsize=8.3)
    for spine in ax.spines.values():
        spine.set_visible(False)
    cb = fig.colorbar(im, ax=ax, fraction=.045, pad=.04, ticks=[0, 50, 100])
    cb.ax.tick_params(labelsize=7)
    footer(fig, 'Dots: scenario groups. Intervals: pointwise 95% group-bootstrap CIs. Confusion matrix: equal group/side/model weights.')
    d = result['transfer_minus_scratch_descriptive']
    export(fig, 'fig01-model-identification',
        f'Four-model identification from strictly preceding gameplay history. (a) Accuracy of E2-only and E1-pre-trained transformers, averaged over three fixed training seeds within each of eight complete held-out scenario groups. Small points are group accuracies; large points and intervals are equal-group means and pointwise 95% whole-group bootstrap confidence intervals. Both variants exceed the 25% balanced baseline (Holm-adjusted Monte Carlo permutation p=0.00001 for each; resolution-limited). This tests identification above chance, not a pre-training benefit; the transferred-minus-scratch difference is {pp(d['effect'])} percentage points (pointwise 95% CI {pp(d['CI95_pointwise'][0])} to {pp(d['CI95_pointwise'][1])}). (b) Transferred classifier confusion probabilities, averaged equally over windows within run, sides within model, models within scenario, scenarios and seeds. Rows show actual model and columns predicted model. The primary cohort has 64 runs and 1,636 overlapping windows, but the independent scenario count is eight. The four recorded versions are GPT-OSS 20B, GLM 5.3 Flash, DeepSeek V4.1 Flash and Gemma 3 27B IT. These are follow-up results after related E2 country/policy test exposure, not a new untouched confirmatory dataset; no claim of unseen-model or unseen-map generalization is made.')


def prediction(result):
    fig, axes = plt.subplots(1, 2, figsize=(7.2, 4.45), gridspec_kw={'width_ratios': [1.05, 1]})
    fig.subplots_adjust(left=.22, right=.98, bottom=.215, top=.785, wspace=.34)
    heading(fig, 'Next-order prediction versus baselines',
            'Exact action-type sets | E1 pre-training followed by E2 fine-tuning | 8 complete scenario groups')
    ax = axes[0]
    methods = [('always_empty', 'Training-majority set', GRAY, 'D'),
               ('repeat', 'Repeat previous set', GRAY, 'D'),
               ('transfer_none', 'No identity', BLUE, 'o'),
               ('transfer_inferred', 'Inferred identity', TEAL, 's'),
               ('transfer_true', 'True identity (oracle)', PURPLE, '^')]
    for y, (key, label, color, marker) in zip(range(4, -1, -1), methods):
        values = list(result['per_group'][key + '_exact'].values())
        mean, interval = estimate(ax, values, y, color, marker)
        assert np.isclose(mean, result['reports']['combined']['metrics'][key + '_exact'])
        ax.text(59, y + .16, f'{100*mean:.2f}', ha='right', fontsize=7.5, color=color)
        row(figure='02', panel='a', series=key, metric='exact_set_accuracy', value=mean,
            ci_lower=interval[0], ci_upper=interval[1])
        for group, value in result['per_group'][key + '_exact'].items():
            row(figure='02', panel='a', series=key, group=group, metric='group_exact_set_accuracy', value=value)
    ax.set(yticks=range(4,-1,-1), yticklabels=[m[1] for m in methods], ylim=(-.55, 4.65), xlabel='Exact-set accuracy (%)')
    accuracy_axis(ax, 60); ax.set_xticks([0,20,40,60])
    ax.set_title('a  Prediction accuracy', loc='left', fontweight='bold', pad=14)
    ax = axes[1]
    for y, key, label in [(1, 'repeat', 'Inferred identity − repeat'), (0, 'transfer_none', 'Inferred identity − no identity')]:
        report = result['primary_tests_transfer_inferred_minus_baseline'][key]
        effect = report['effect'] * 100
        ci = np.array(report['CI95_pointwise']) * 100
        ax.errorbar(effect, y, xerr=[[effect-ci[0]], [ci[1]-effect]], fmt='s', color=TEAL,
                    markersize=5, linewidth=1.35, capsize=3)
        ax.text(0, y + .36, label, transform=ax.get_yaxis_transform(), fontsize=7.1, va='center')
        ax.text(0, y - .29, f'Δ = {effect:+.2f} pp; Holm p = {report["p_holm"]:.3f}',
                transform=ax.get_yaxis_transform(), fontsize=7.1, color=MUTED)
        row(figure='02', panel='b', series=key, metric='paired_accuracy_difference', value=report['effect'],
            ci_lower=report['CI95_pointwise'][0], ci_upper=report['CI95_pointwise'][1], p_holm=report['p_holm'])
    ax.axvline(0, color=GRAY, linestyle='--', linewidth=1)
    ax.set(xlim=(-4, 12), ylim=(-.65,1.75), yticks=[], xlabel='Accuracy difference (percentage points)')
    ax.set_xticks([-4,0,4,8,12]); ax.xaxis.grid(True, color='#e5e9ed', linewidth=.6); ax.set_axisbelow(True)
    ax.spines['left'].set_visible(False)
    ax.set_title('b  Paired contrasts', loc='left', fontweight='bold', pad=14)
    tests = result['primary_tests_transfer_inferred_minus_baseline']
    r, n = tests['repeat'], tests['transfer_none']
    passing = [label for key, label in [('repeat', 'vs repeat'), ('transfer_none', 'vs no identity')] if tests[key]['p_holm'] < .05]
    footer(fig, 'Intervals: pointwise 95% group-bootstrap CIs. Holm over both contrasts; ' + (' and '.join(passing) + ' passes' if passing else 'neither passes') + ' α = 0.05.', .055)
    footer(fig, '64 runs / 1,636 windows; mean of 3 policy seeds; cutoff = 0.5. Prediction concerns action types, not detailed commands.', .023)
    export(fig, 'fig02-prediction-baselines',
        f'Next-action-type-set prediction on eight complete held-out E2 scenario groups (64 runs; 1,636 overlapping windows). All learned predictors in this figure use E1 pre-training followed by E2 fine-tuning and average three fixed policy seeds within groups. (a) Exact-set accuracy for the training-majority empty-set baseline, repetition of the previous actual reply set, and matched predictors with no identity, inferred four-model identity, or true identity (descriptive oracle). The inferred label comes from the frozen pre-trained classifier seed 0; current target orders are excluded from inputs. The two identity-trained policies share the same backbone/action-head initialization as their no-identity controls; no-identity embeddings remain zero/frozen. Dots and pointwise 95% CIs use whole scenario groups. (b) Paired accuracy differences for the inferred-identity pipeline against persistence and the matched no-identity predictor. Inferred identity differs from persistence by {pp(r['effect'])} percentage points (pointwise 95% CI {pp(r['CI95_pointwise'][0])} to {pp(r['CI95_pointwise'][1])}; Holm p={r['p_holm']:.5g}) and from no identity by {pp(n['effect'])} points ({pp(n['CI95_pointwise'][0])} to {pp(n['CI95_pointwise'][1])}; Holm p={n['p_holm']:.5g}). {holm_decision(tests)} Intervals are pointwise, not multiplicity-adjusted. These are follow-up comparisons after related test-score exposure. Unknown target types remain in the exact-set truth and force neural misses when unrepresentable.')


def model_breakdown(result, runs):
    fig, ax = plt.subplots(figsize=(7.2, 3.85))
    fig.subplots_adjust(left=.19, right=.975, bottom=.22, top=.76)
    heading(fig, 'Prediction accuracy differs across model identities',
            'Descriptive model-specific results | Same 8 complete scenario groups | E1-pre-trained predictors')
    methods = [('repeat', 'Repeat previous set', GRAY, 'D', .21),
               ('transfer_none', 'No identity', BLUE, 'o', 0),
               ('transfer_inferred', 'Inferred identity', TEAL, 's', -.21)]
    groups = result['primary_groups']
    for model_i, (name, short) in enumerate(zip(result['classes'], NAMES)):
        y = 3 - model_i
        for key, label, color, marker, offset in methods:
            values = []
            for group in groups:
                sides = [r[key + '_exact'] for r in runs if r['model'] == name and r['group'] == group]
                assert len(sides) == 2
                values.append(np.mean(sides))
            mean, interval = estimate(ax, values, y + offset, color, marker, points=False)
            assert np.isclose(mean, result['per_model'][name][key + '_exact'])
            row(figure='S1', panel='a', series=key, model=short, metric='model_exact_set_accuracy', value=mean,
                ci_lower=interval[0], ci_upper=interval[1])
    ax.set(yticks=range(3,-1,-1), yticklabels=NAMES, ylim=(-.6,3.6), xlabel='Exact next-order-set accuracy (%)')
    accuracy_axis(ax)
    handles = [Line2D([],[],color=c,marker=m,linestyle='-',markersize=4,label=label) for key,label,c,m,o in methods]
    fig.legend(handles=handles, loc='upper center', bbox_to_anchor=(.55,.845), ncol=3,
               frameon=False, fontsize=7.5, handlelength=1.5, columnspacing=1.7)
    footer(fig, 'Intervals: descriptive pointwise 95% scenario-bootstrap CIs; no per-model significance tests. Means over 3 policy seeds.', .047)
    g = result['per_model'][result['classes'][3]]
    gemma = f"persistence {pp(g['repeat_exact'])}%, no identity {pp(g['transfer_none_exact'])}%, inferred identity {pp(g['transfer_inferred_exact'])}%"
    footer(fig, f'Gemma: {gemma}.', .018)
    export(fig, 'figS01-prediction-by-model',
        f'Descriptive next-action-type-set accuracy by actual model identity. For each model, windows are averaged within run, the two sides within a scenario, and the eight complete scenarios equally; policy-seed accuracies are averaged inside scenarios. Intervals are pointwise 95% bootstraps over the same eight complete scenario groups and are not adjusted for model-level comparisons. No per-model significance tests are claimed. The learned predictors use E1 pre-training followed by E2 fine-tuning. Persistence performs particularly well for Gemma ({pp(g['repeat_exact'])}%, versus {pp(g['transfer_none_exact'])}% without identity and {pp(g['transfer_inferred_exact'])}% with inferred identity). The overall numerical prediction gain therefore does not apply uniformly across model identities.')


def sensitivity(classification_result, prediction_result):
    fig, axes = plt.subplots(1,2,figsize=(7.2,3.75),gridspec_kw={'width_ratios':[.8,1.2]})
    fig.subplots_adjust(left=.235,right=.91,bottom=.235,top=.78,wspace=.25)
    heading(fig, 'Cohort and missingness sensitivity',
            'Descriptive equal-group means | Original and added cohorts shown separately')
    cohorts = ['original','added','combined','available_run_sensitivity']
    labels = ['Original (4 groups)', 'Added (4 groups)', 'Complete (8 groups)', 'Available (12 groups)*']
    cls = np.array([[classification_result['classification'][v][c]['equal_group_accuracy'] for v in ['scratch','transfer']] for c in cohorts])*100
    prediction_cohorts = ['original','added','combined','available_runs']
    keys = ['repeat','transfer_none','transfer_inferred']
    pred = np.array([[prediction_result['reports'][c]['metrics'][k+'_exact'] for k in keys] for c in prediction_cohorts])*100
    for ax, matrix, columns, title, panel in [(axes[0],cls,['E2 only','E1 pre-trained'],'a  Model identification','a'),
                                             (axes[1],pred,['Repeat\nprevious','No\nidentity','Inferred\nidentity'],'b  Next-order prediction','b')]:
        im = ax.imshow(matrix,vmin=0,vmax=100,cmap='Blues',aspect='auto')
        ax.set(xticks=range(len(columns)),xticklabels=columns,yticks=range(4),
               yticklabels=labels if panel=='a' else ['']*4)
        ax.tick_params(length=0,labelsize=7.4)
        ax.set_title(title,loc='left',fontweight='bold',pad=12,fontsize=9)
        for i in range(4):
            for j in range(len(columns)):
                ax.text(j,i,f'{matrix[i,j]:.2f}%',ha='center',va='center',fontsize=8,color='white' if matrix[i,j]>60 else INK)
                row(figure='S2',panel=panel,series=columns[j].replace('\n',' '),cohort=cohorts[i],
                    metric='classification_accuracy' if panel=='a' else 'prediction_exact_set_accuracy',value=matrix[i,j]/100)
        for spine in ax.spines.values():
            spine.set_visible(False)
    cb = fig.colorbar(im,ax=axes,fraction=.025,pad=.025,ticks=[0,50,100])
    cb.ax.tick_params(labelsize=7); cb.set_label('Accuracy (%)',fontsize=7.5)
    footer(fig,'* Available-run sensitivity includes incomplete groups; each available side is averaged within its model before group averaging.',.055)
    footer(fig,'No cohort significance tests. Prediction panels show E1-pre-trained models; original/added complete groups each have n = 4.',.023)
    export(fig,'figS02-cohort-sensitivity',
        'Descriptive sensitivity to collection cohort and technical eligibility. Rows show four original complete groups, four added complete groups, the eight-group primary cohort, and an available-run sensitivity including all twelve planned groups. (a) Four-model classification accuracy for E2-only and E1-pre-trained classifiers. (b) Next-action-type-set prediction for persistence and E1-pre-trained policies without identity or with inferred identity. In the twelve-group sensitivity, available sides are averaged within model, the four models within group, and groups equally; incomplete groups do not satisfy the primary complete-coverage rule. The twelve-group cohort has 92 usable runs and 2,379 windows. Values are descriptive means, without cohort-specific hypothesis tests; no confidence intervals are implied by the heatmap. Related test exposure and technical censoring limit confirmatory/generalization claims.')


def finish():
    layout = []
    for name, fig in FIGURES:
        fig.canvas.draw()
        renderer = fig.canvas.get_renderer()
        width, height = fig.bbox.width, fig.bbox.height
        clipped = []
        for artist in fig.findobj(match=Text):
            if not artist.get_visible() or not artist.get_text().strip():
                continue
            bounds = artist.get_window_extent(renderer)
            if bounds.x0 < -1 or bounds.y0 < -1 or bounds.x1 > width+1 or bounds.y1 > height+1:
                clipped.append(artist.get_text())
        layout.append({'figure':name,'clipped_text':clipped})
    (OUT/'layout-check.json').write_text(json.dumps(layout,indent=2),encoding='utf-8')
    assert not any(item['clipped_text'] for item in layout),layout
    fields = ['figure','panel','series','cohort','group','model','predicted_model','metric','value','ci_lower','ci_upper','p_holm']
    with (OUT/'plot-data.csv').open('x',newline='',encoding='utf-8') as stream:
        writer=csv.DictWriter(stream,fieldnames=fields); writer.writeheader(); writer.writerows(ROWS)
    with (OUT/'captions.md').open('x',encoding='utf-8') as stream:
        stream.write('# Draft paper captions\n\n')
        for name,caption in CAPTIONS:
            stream.write(f'## {name}\n\n{caption}\n\n')
    with PdfPages(OUT/'all-figures.pdf') as pdf:
        for name,fig in FIGURES:
            pdf.savefig(fig)
    fig, axes=plt.subplots(2,2,figsize=(14.4,8.6))
    fig.subplots_adjust(left=.005,right=.995,bottom=.005,top=.995,wspace=.01,hspace=.01)
    for ax,(name,_) in zip(axes.flat,FIGURES):
        ax.imshow(plt.imread(OUT/f'{name}.png')); ax.axis('off')
    fig.savefig(OUT/'preview.png',dpi=160)
    plt.close(fig)
    shutil.copy2(Path(__file__),OUT/'build_figures.py')
    readme = '''# Experiment 2 paper figures

Main figures: `fig01-model-identification` and `fig02-prediction-baselines`.
Supplementary figures: `figS01-prediction-by-model` and `figS02-cohort-sensitivity`.
Each has vector PDF/SVG and 600-dpi PNG. `all-figures.pdf` is a four-page proof;
`preview.png` is a contact sheet. All figures are 7.2 inches wide (about 183 mm),
matching the earlier E1 paper-figure style. PDF embeds TrueType fonts; SVG keeps
editable text. Resize vector files for the target journal.

`captions.md` contains full draft captions with statistical scope and limitations.
`plot-data.csv` stores plotted means, intervals, group points, and adjusted p-values;
values are proportions, not percentages (accuracy differences are proportion units).
Classification intervals are copied from the frozen result report. New absolute
prediction and per-model display intervals are descriptive whole-scenario
bootstraps (50,000 resamples, seed 20261212), not additional significance tests.

The 1,636 primary windows overlap. Independent sample count is eight scenario
groups, with 64 runs and three fixed training seeds averaged within groups. Small
dots in main accuracy panels are group means, not independent windows. All twelve
planned groups remain in the sensitivity figure (92 usable runs / 2,379 windows).

Classification exceeds chance for these known model versions. Prediction follow-up: {DECISION}
Pointwise CIs are not multiplicity-adjusted.
These studies followed earlier related E2 test-score exposure and are not new
untouched confirmatory datasets. No figures claim unseen-model generalization,
detailed-command prediction or tactical improvement.

No data were refitted. Performance inputs: `{CLS_NAME}` and `{PRED_NAME}`.
Input reports, checkpoint seals,
and prior verification records were checked; original frozen files remain intact.
`provenance.json` records source checksums. The copied plotting source reads paths
from the repository; use `tools/experiments/build_e2_paper_figures.py` to rebuild
into a fresh directory (`--output-directory outputs/your-new-figure-directory`).
Original result/plan/checkpoint files are never overwritten.
'''
    readme = readme.replace('{DECISION}', DECISION).replace('{CLS_NAME}', CLS.name).replace('{PRED_NAME}', PRED.name)
    (OUT/'README.md').write_text(readme,encoding='utf-8')
    (OUT/'provenance.json').write_text(json.dumps({'sources_sha256':SOURCES,
        'plotting_script_sha256':sha(Path(__file__)),'rows':len(ROWS),'figure_count':len(FIGURES),
        'original_frozen_files_verified':278,'training_performed':False,'new_hypothesis_tests':False,
        'display_bootstrap':'50000 whole-group resamples; seed20261212; pointwise95% intervals'},indent=2),encoding='utf-8')
    before = dict(SOURCES)
    for path,digest in before.items():
        assert sha(path)==digest,path
    verify()
    artifacts = {p.name:sha(p) for p in OUT.iterdir() if p.is_file() and p.name!='manifest.json'}
    (OUT/'manifest.json').write_text(json.dumps({'files_sha256':artifacts,'numeric_checks_passed':True,
        'visual_review':'Pending PNG inspection'},indent=2),encoding='utf-8')
    print(json.dumps({'output':str(OUT),'figures':[name for name,_ in FIGURES],'plotted_rows':len(ROWS),
                      'frozen_sources_unchanged':True},indent=2),flush=True)


def main():
    assert not OUT.exists(),'Use a fresh directory; do not overwrite completed figures'
    verify()
    c,p = read(CLS/'results.json'),read(PRED/'results.json')
    runs = read(PRED/'run-scores.json')
    assert c['primary_groups']==p['primary_groups'] and len(c['primary_groups'])==8
    assert c['primary_runs']==p['primary_runs']==64 and c['primary_windows']==p['primary_windows']==1636
    OUT.mkdir()
    global DECISION
    DECISION = holm_decision(p['primary_tests_transfer_inferred_minus_baseline'])
    classification(c); prediction(p); model_breakdown(p,runs); sensitivity(c,p); finish()


if __name__=='__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--output-directory',type=Path)
    args = parser.parse_args()
    if args.output_directory:
        OUT = args.output_directory if args.output_directory.is_absolute() else ROOT / args.output_directory
    main()
