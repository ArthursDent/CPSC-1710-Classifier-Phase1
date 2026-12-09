import fs from 'node:fs/promises';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
const runtime='C:/Users/Andrew/.cache/codex-runtimes/codex-primary-runtime/dependencies';
process.env.RUNTIME_NODE_MODULES=runtime+'/node/node_modules';
process.env.RUNTIME_NODE=runtime+'/node/bin/node.exe';
const skill='C:/Users/Andrew/.codex/plugins/cache/openai-primary-runtime/presentations/26.1130.10127/skills/presentations';
const {Presentation,PresentationFile}=await import(pathToFileURL(runtime+'/node/node_modules/@oai/artifact-tool/dist/artifact_tool.mjs'));
const {makeSpeakerNotesParagraphs,finalizePresentation}=await import(pathToFileURL(skill+'/container_tools/artifact_tool_utils.mjs'));
const {defineLayoutSlot,fillLayoutSlot}=await import(pathToFileURL(skill+'/container_tools/native_layout_slots.mjs'));
const root=path.resolve('outputs/next-decision-results-slide');
const resultPath='C:/dev/neural-network-practice/w12-test-predictor-results.json';
const r=JSON.parse(await fs.readFile(resultPath,'utf8'));
const seeds=Object.values(r.models);
if(seeds.length!==3 || r.partitions.test.windows!==1433 || r.order_types.length!==21)throw Error('Unexpected predictor evaluation');
const metrics=['exact_set_match','micro_f1','macro_f1'];
const mean=(kind,metric)=>seeds.reduce((sum,seed)=>sum+seed.test[kind][metric],0)/seeds.length;
const pct=value=>(100*value).toFixed(1)+'%';
for(const kind of ['commander_rate','repeat_last'])for(const metric of metrics){
 if(!seeds.every(s=>s.test[kind][metric]===seeds[0].test[kind][metric]))throw Error('Baseline varies across seeds');
}
const rows=[['commander_rate','Commander rate baseline'],['repeat_last','Repeat last decision'],
 ['model','Transformer (0.5 cutoff)'],['model_tuned','Transformer (dev cutoffs)']];
const values=[['Predictor','Exact set','Micro F1','Macro F1'],...rows.map(([key,label])=>[label,...metrics.map(metric=>pct(mean(key,metric)))])];
const C={bg:'#0a1325',panel:'#14253d',white:'#eef4ff',muted:'#9db0cc',teal:'#48e0c4',gold:'#ffc675'};
const p=Presentation.create({slideSize:{width:1280,height:720}});
const master=p.masters.add('Prediction results');
const layout=p.layouts.add('Next-decision results');layout.setParentLayoutId(master.id);
const role=(name,type,index,position,size,color,bold=false)=>defineLayoutSlot(layout,{name,type,index,position,
 style:{fontFamily:'Arial',fontSize:`${size}pt`,color,bold,insets:0}});
const title=role('Title','title',0,{left:52,top:38,width:1176,height:65},32,C.white,true);
const subtitle=role('Subtitle','subtitle',1,{left:52,top:116,width:1176,height:52},18,C.muted);
const footer=role('Source footnote','body',2,{left:52,top:655,width:1176,height:46},10,C.muted);
const s=p.slides.add({layoutId:layout.id});s.background.fill=C.bg;
fillLayoutSlot(s,title,'Exact order-type matches remain below 30%');
fillLayoutSlot(s,subtitle,'Predict the next set of order types from prior decisions and the current observation');
function text(x,y,w,h,str,size=17,color=C.white,bold=false,name='Explanation'){
 const a=s.shapes.add({name,geometry:'textbox',position:{left:x,top:y,width:w,height:h},fill:'none',line:{fill:'none',width:0}});
 a.text=str;a.text.style={fontFamily:'Arial',fontSize:`${size}pt`,color,bold,insets:0};return a;
}
text(52,194,820,35,'Next-decision test scores',22,C.teal,true,'Panel heading');
text(904,194,324,35,'Reading the scores',22,C.gold,true,'Panel heading');
const t=s.tables.add({rows:5,columns:4,left:52,top:247,width:820,height:290,columnWidths:[355,155,155,155],values});
t.borders.assign({fill:C.bg,width:2,style:'solid'});
for(let i=0;i<5;i++)for(let j=0;j<4;j++){
 const cell=t.getCell(i,j);cell.fill=i===0?'#22344c':C.panel;
 cell.text.style={fontFamily:'Arial',fontSize:'17pt',color:i===0?C.muted:C.white,bold:i===0,alignment:j===0?'left':'right',insets:10};
}
text(904,249,324,30,'Exact set',18,C.white,true,'Panel heading');
text(904,284,324,58,'Every order type must match.',17,C.muted);
text(904,352,324,30,'Micro F1',18,C.white,true,'Panel heading');
text(904,387,324,58,'Pool all order-type predictions.',17,C.muted);
text(904,455,324,30,'Macro F1',18,C.white,true,'Panel heading');
text(904,490,324,75,'Average across the 17 types present in test decisions.',17,C.muted);
text(52,578,1176,38,'Dev cutoffs raise macro F1 but reduce complete set matches',22,C.teal,true);
text(52,622,1176,25,'Each neural result averages three training seeds. Targets and order parameters are outside this task.',15,C.muted);
fillLayoutSlot(s,footer,'Source: saved next-decision predictor test evaluation. Test: 1,433 windows, 48 runs, six matched groups.\nOffline evaluation uses known commander identity and a previously used test split. Live prediction accuracy remains unmeasured.');
s.speakerNotes.text=makeSpeakerNotesParagraphs({cues:[
 'This slide evaluates the next decision, specifically the set of order types the commander will issue. It does not report commander-identification accuracy.',
 'The transformer receives earlier completed decisions and the current request-time observation. Current chosen orders are removed from its inputs. Each input window has 12 steps, and evaluation scores its last step.',
 'A decision can contain multiple order types. Exact set match requires all predicted types to match the actual set, including a correct empty set. It ignores targets, parameters, counts and order sequence.',
 'Micro F1 pools true positives, false positives and false negatives across all 21 output types. Macro F1 gives equal weight to the 17 types with actual positives in this test split. Displayed F1 values use a percentage scale.',
 'The commander-rate baseline uses each known commander’s training frequency for each order type with a 0.5 threshold. Repeat-last copies the previous decision’s order-type set.',
 'The scratch transformer uses three random seeds, 30 training epochs and batch size 64, choosing the lowest development loss checkpoint. Fixed cutoff means 0.5 for each type. Dev cutoffs choose each type’s cutoff by development F1, on a 0.05 to 0.95 grid, before test evaluation.',
 'Tuning cutoffs raises mean macro F1 from 21.2% to 32.4% but lowers mean exact set match from 27.1% to 15.8%. Mean micro F1 rounds to 58.7% for both variants. Repeat-last reaches 32.2% macro F1, close to the tuned neural result.',
 'The evaluation supplies the true commander identity to the predictor’s learned embedding. The live feature uses an inferred identity and therefore can compound identification errors. Two agreeing identification windows can make the same mistake. These test values are not measured live performance.',
 'The 1,433 overlapping windows come from 48 runs in six matched groups. They are correlated, not 1,433 independent matches. This previously used test split cannot establish a fresh held-out confirmation. Three seeds describe training variation, not uncertainty across new matches.'
],sources:[resultPath,
 'experiments/neural-network-practice/neural_network_practice_codex.py: prepare_policy_inputs, policy_metrics, evaluate_policy and tune_thresholds',
 'C:/dev/neural-network-practice/w12-test-predictor.log',
 'Style reference: outputs/sc2-classifier-results-slide/deliverable/sc2-classifier-results.pptx; navy palette, Arial typography, table hierarchy and footer placement only'
]});
await fs.mkdir(root+'/build',{recursive:true});await fs.mkdir(root+'/deliverable',{recursive:true});
await fs.writeFile(root+'/build/values.json',JSON.stringify({values,source:resultPath,partitions:r.partitions,metrics:Object.fromEntries(rows.map(([key])=>[key,Object.fromEntries(metrics.map(m=>[m,mean(key,m)]))]))},null,2));
await fs.writeFile(root+'/build/slide.png',new Uint8Array(await(await p.export({slide:s,format:'png',scale:1})).arrayBuffer()));
const candidatePath=root+'/build/candidate.pptx';
await(await PresentationFile.exportPptx(p)).save(candidatePath);
await finalizePresentation({workspaceDir:root,candidatePath,finalPath:root+'/deliverable/next-decision-prediction-results.pptx',
 pythonExecutable:runtime+'/python/python.exe',integrityValidatorPath:skill+'/container_tools/inspect_presentation_package_integrity.py',
 layoutValidatorPath:skill+'/container_tools/inspect_presentation_layout_geometry.py',layoutArgs:['--expected-slide-size-emu','12192000,6858000','--validate-bullet-geometry','--require-native-table-slide','1'],
 requestedSlideCount:1,fontPolicy:{basis:'design',families:['Arial']},requiredNativeTableOwnerSlides:[1],requiredNativeChartOwnerSlides:[],
 verifyArtifactToolImport:true,receiptPath:root+'/build/validation.json'});
console.log('Next-decision prediction slide ready');
