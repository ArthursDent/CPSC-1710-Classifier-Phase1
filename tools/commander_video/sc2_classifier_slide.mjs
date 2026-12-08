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
const root=path.resolve('outputs/sc2-classifier-results-slide');
const resultPath=path.resolve('outputs/sc2-classifier-20261207/results.json');
const r=JSON.parse(await fs.readFile(resultPath,'utf8'));
if(r.test_evaluated!==false || Object.keys(r.models).length!==6 || !r.summary)throw Error('Paired three-seed dev experiment must be complete');
await fs.mkdir(root+'/build',{recursive:true});await fs.mkdir(root+'/deliverable',{recursive:true});
const pct=v=>(v*100).toFixed(1)+'%';
const fmt=(arm,level)=>pct(r.summary[arm][level].mean);
const values=[['Classifier','Window','Whole run'],
 ['Majority baseline',pct(r.majority.window.balanced_accuracy),pct(r.majority.run.balanced_accuracy)],
 ['Logistic baseline',pct(r.logistic.window.balanced_accuracy),pct(r.logistic.run.balanced_accuracy)],
 ['Transformer from scratch',fmt('scratch','window'),fmt('scratch','run')],
 ['StarCraft pretrained',fmt('sc2_pretrained','window'),fmt('sc2_pretrained','run')]];
const delta=level=>{const n=100*(r.summary.sc2_pretrained[level].mean-r.summary.scratch[level].mean);return (n>=0?'+':'')+n.toFixed(1);};
const C={bg:'#0a1325',panel:'#14253d',white:'#eef4ff',muted:'#9db0cc',teal:'#48e0c4',gold:'#ffc675'};
const p=Presentation.create({slideSize:{width:1280,height:720}});
const master=p.masters.add('Experiment results');const layout=p.layouts.add('One-slide classifier results');layout.setParentLayoutId(master.id);
const title=defineLayoutSlot(layout,{name:'Title',type:'title',index:0,position:{left:52,top:38,width:1176,height:65},style:{fontFamily:'Arial',fontSize:'32pt',color:C.white,bold:true,insets:0}});
const s=p.slides.add({layoutId:layout.id});s.background.fill=C.bg;
fillLayoutSlot(s,title,'StarCraft pretraining for commander identification');
function text(x,y,w,h,str,size=17,color=C.white,bold=false,name='Explanation'){
 const a=s.shapes.add({name,geometry:'textbox',position:{left:x,top:y,width:w,height:h},fill:'none',line:{fill:'none',width:0}});a.text=str;a.text.style={fontFamily:'Arial',fontSize:`${size}pt`,color,bold,insets:0};return a;
}
text(52,116,1176,40,'Development balanced accuracy, four commander identities, 12-decision windows',18,C.muted,false,'Subtitle');
text(52,194,760,35,'Matched classifier comparison',22,C.teal,true,'Panel heading');
text(870,194,358,35,'Experiment setup',22,C.gold,true,'Panel heading');
const t=s.tables.add({rows:5,columns:3,left:52,top:247,width:760,height:290,columnWidths:[400,180,180],values});
t.borders.assign({fill:C.bg,width:2,style:'solid'});
for(let i=0;i<5;i++)for(let j=0;j<3;j++){
 const cell=t.getCell(i,j);cell.fill=i===0?'#22344c':i===4?'#173e43':C.panel;
 cell.text.style={fontFamily:'Arial',fontSize:'18pt',color:i===0?C.muted:i===4?C.teal:C.white,bold:i===0||i===4,alignment:j===0?'left':'right',insets:12};
}
text(870,253,358,210,'5 StarCraft pretraining epochs\n10 classifier training epochs\n3 paired random seeds\nSame starting weights\nSame fine-tuning minibatches',17,C.white);
text(870,475,358,70,'Transfer: encoder, positions\nand normalization',17,C.muted);
text(52,566,1176,38,`Change versus scratch: ${delta('window')} pp per window, ${delta('run')} pp per whole run`,22,C.teal,true);
text(52,616,1176,30,'Neural figures are means across three seeds. These dev results are exploratory.',16,C.muted);
text(52,663,1176,25,`Source: paired classifier experiment, 7 Dec 2026. Dev: ${r.partitions.dev.windows.toLocaleString()} windows, ${r.partitions.dev.runs} runs, ${r.partitions.dev.groups} groups. Spent test split excluded.`,10,C.muted,false,'Source footnote');
s.speakerNotes.text=makeSpeakerNotesParagraphs({cues:[
 'This is the requested classifier experiment. It identifies commanders rather than predicting their next orders.',
 'The main experiment uses the existing fixed 20 training groups and six development groups. No test rows enter fitting, normalization, epoch selection or evaluation.',
 'Each paired seed starts from identical weights. Fine-tuning has the same dropout RNG seed and minibatch order in both arms. A new AdamW optimizer starts fine-tuning in both arms.',
 'The auxiliary source task predicts nine coarse action types per StarCraft step. The source input includes the previous coarse action. It uses a source-only input projection and output head, with causal attention.',
 'The classifier retains its original input projection, final CLS readout and four-class head. StarCraft pretraining transfers the shared encoder, normalization and first nine positional vectors. Other target parameters remain at their original initialization.',
 'Source training uses 40,000 player sequences from 20,000 prepared scenarios. The fixed replay-disjoint source holdout is for reporting source BCE, without source checkpoint selection.',
 'Classifier checkpoint selection uses lowest development cross-entropy, just as in the original classifier. The dev split has been used previously, so this is not a fresh held-out confirmation.',
 ...['scratch','sc2_pretrained'].map(arm=>`${arm}: window balanced accuracy ${r.summary[arm].window.mean.toFixed(4)} +/- ${r.summary[arm].window.std.toFixed(4)}, run ${r.summary[arm].run.mean.toFixed(4)} +/- ${r.summary[arm].run.std.toFixed(4)} (population SD over three seeds).`),
 'Overlapping windows are correlated. Three seeds measure training variation rather than sampling uncertainty across independent games.'
],sources:[resultPath,'experiments/neural-network-practice/sc2_classifier.py','outputs/sc2-classifier-20261207.log','outputs/sc2-classifier-tests.log']});
await fs.writeFile(root+'/build/values.json',JSON.stringify({values,summary:r.summary},null,2));
const image=await p.export({slide:s,format:'png',scale:1});await fs.writeFile(root+'/build/slide.png',new Uint8Array(await image.arrayBuffer()));
const candidatePath=root+'/build/candidate.pptx';await(await PresentationFile.exportPptx(p)).save(candidatePath);
await finalizePresentation({workspaceDir:root,candidatePath,finalPath:root+'/deliverable/sc2-classifier-results.pptx',pythonExecutable:runtime+'/python/python.exe',integrityValidatorPath:skill+'/container_tools/inspect_presentation_package_integrity.py',layoutValidatorPath:skill+'/container_tools/inspect_presentation_layout_geometry.py',layoutArgs:['--expected-slide-size-emu','12192000,6858000','--validate-bullet-geometry','--require-native-table-slide','1'],requestedSlideCount:1,fontPolicy:{basis:'design',families:['Arial']},requiredNativeTableOwnerSlides:[1],requiredNativeChartOwnerSlides:[],verifyArtifactToolImport:true,receiptPath:root+'/build/validation.json'});
console.log('Classifier results slide ready');
