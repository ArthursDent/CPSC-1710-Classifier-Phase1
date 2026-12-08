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
const root=path.resolve('outputs/project-results-slide');
await fs.mkdir(root+'/build',{recursive:true});await fs.mkdir(root+'/deliverable',{recursive:true});
const dataRoot='C:/dev/neural-network-practice';
const read=async name=>JSON.parse(await fs.readFile(`${dataRoot}/${name}`,'utf8'));
const logistic=await read('w12-test-logistic-results.json');
const transformer=await read('w12-test-transformer-results.json');
const attention=await read('w12-test-structured-attention-results.json');
const sc2=await read('w12-predictor-sc2-s3-results.json');
const mean=a=>a.reduce((x,y)=>x+y,0)/a.length;
const pct=v=>(100*v).toFixed(1)+'%';
const avgIdentity=(d,level)=>mean(Object.values(d.models).map(v=>(v.test.model??v.test)[level].balanced_accuracy));
const originMajority=logistic.models.logistic.test.majority_baseline;
const identity=[['Classifier','Window','Whole run'],
 ['Majority baseline',pct(originMajority.window.balanced_accuracy),pct(originMajority.run.balanced_accuracy)],
 ['Logistic baseline',pct(avgIdentity(logistic,'window')),pct(avgIdentity(logistic,'run'))],
 ['Your transformer',pct(avgIdentity(transformer,'window')),pct(avgIdentity(transformer,'run'))],
 ['Structured attention',pct(avgIdentity(attention,'window')),pct(avgIdentity(attention,'run'))]];
const avgSc2=(prefix,key)=>mean(Object.entries(sc2.models).filter(([k])=>k.startsWith(prefix)).map(([,v])=>v.dev.model[key]));
const repeat=Object.values(sc2.models)[0].dev.repeat_last;
const transfer=[['Predictor','Micro F1','Macro F1'],
 ['Repeat-last baseline',pct(repeat.micro_f1),pct(repeat.macro_f1)],
 ['From scratch',pct(avgSc2('predictor','micro_f1')),pct(avgSc2('predictor','macro_f1'))],
 ['StarCraft pretrained',pct(avgSc2('pretrained','micro_f1')),pct(avgSc2('pretrained','macro_f1'))]];
if(logistic.partitions.test.windows!==1433 || sc2.partitions.dev.windows!==1326)throw Error('Unexpected evaluation cohort');
const p=Presentation.create({slideSize:{width:1280,height:720}});
const C={bg:'#0a1325',panel:'#14253d',white:'#eef4ff',muted:'#9db0cc',teal:'#48e0c4',blue:'#69a8ff',purple:'#b095ff',gold:'#ffc675'};
const master=p.masters.add('Results');const layout=p.layouts.add('Project results');layout.setParentLayoutId(master.id);
const title=defineLayoutSlot(layout,{name:'Title',type:'title',index:0,position:{left:52,top:38,width:1176,height:65},style:{fontFamily:'Arial',fontSize:'32pt',color:C.white,bold:true,insets:0}});
const s=p.slides.add({layoutId:layout.id});s.background.fill=C.bg;
fillLayoutSlot(s,title,'Identity improves, StarCraft transfer shows no gain');
function text(x,y,w,h,str,size=17,color=C.white,bold=false,name='Explanation'){
 const a=s.shapes.add({name,geometry:'textbox',position:{left:x,top:y,width:w,height:h},fill:'none',line:{fill:'none',width:0}});a.text=str;a.text.style={fontFamily:'Arial',fontSize:`${size}pt`,color,bold,insets:0};return a;
}
text(52,116,1176,42,'Main project results against baseline, using the saved 12-decision experiments',18,C.muted,false,'Subtitle');
text(52,191,570,36,'Commander identification',22,C.teal,true,'Panel heading');
text(52,232,570,32,'Test balanced accuracy, higher is better',17,C.muted);
text(688,191,540,36,'StarCraft pretraining',22,C.gold,true,'Panel heading');
text(688,232,540,32,'Decision prediction on dev, higher is better',17,C.muted);
function table(x,width,values,highlight){
 const t=s.tables.add({rows:values.length,columns:3,left:x,top:280,width,height:values.length*52,columnWidths:[width-252,126,126],values});
 t.borders.assign({fill:C.bg,width:2,style:'solid'});
 for(let r=0;r<values.length;r++)for(let c=0;c<3;c++){
  const cell=t.getCell(r,c);cell.fill=r===0?'#22344c':r===highlight?'#173e43':C.panel;
  cell.text.style={fontFamily:'Arial',fontSize:'17pt',color:r===0?C.muted:r===highlight?C.teal:C.white,bold:r===0||r===highlight,alignment:c===0?'left':'right',insets:10};
 }
 return t;
}
table(52,570,identity,4);table(688,540,transfer,-1);
const gain=(100*(avgIdentity(transformer,'window')-avgIdentity(logistic,'window'))).toFixed(1);
text(52,558,570,65,`Your transformer gains ${gain} pp over logistic\non test-window balanced accuracy`,18,C.teal,true);
text(688,510,540,102,'StarCraft adds no gain over scratch.\nBoth predictors trail repeat-last\non macro F1 across action types.',18,C.gold,true);
text(52,644,1176,24,'Test: 1,433 windows, 48 runs, 6 matched groups. Dev: 1,326 windows, 48 runs, 6 groups. Neural results: mean of 3 seeds.',10,C.muted,false,'Source footnote');
text(52,672,1176,24,'Source: saved project evaluations, 5 Dec 2026. Neural identity tests followed the logistic test. StarCraft result is dev-only.',10,C.muted,false,'Source footnote');
s.speakerNotes.text=makeSpeakerNotesParagraphs({cues:[
 'Commander identity has four classes: DeepSeek, MiniMax, GPT-OSS and GLM. Balanced accuracy gives each class equal weight. Majority baseline balanced accuracy is 25%.',
 'The identity table uses the same frozen test groups. Logistic regression has one deterministic result, while transformer and structured-attention figures average three seeds. Whole-run predictions average probabilities over windows.',
 'The transformer test window mean is 90.443%, compared with logistic 88.14%, a 2.303 percentage-point gain. Structured attention reaches about 92.68% and 95.83% on whole runs.',
 'The neural identity evaluations were performed after the logistic test had been viewed. Treat the cross-model ranking as an exploratory comparison on a spent test set.',
 'The StarCraft experiment is a different task: predicting the next set of order types, conditioned on commander identity, the previous decision and current observation. Both arms share the previous-decision coarse-action input. Only pretraining differs.',
 'StarCraft micro F1 is 58.200%, compared with 58.472% from scratch, a decrease of 0.272 percentage points. Macro F1 is 19.667% versus 19.753%. There is no evidence of improved transfer in this experiment.',
 'Repeat-last macro F1 is 29.296%, higher than both learned predictors. Micro F1 pools action decisions, whereas macro F1 gives each action type equal weight.',
 'StarCraft pretraining used a 20,000-scenario slice, five pretraining epochs, 30 fine-tuning epochs and three seeds. Values shown use the fixed 0.5 threshold, not dev-tuned thresholds.',
 'Windows overlap and are correlated. Group counts, rather than window counts alone, determine the amount of independent evaluation evidence.'
],sources:[
 `${dataRoot}/w12-test-logistic-results.json, models.logistic.test.model and majority_baseline`,
 `${dataRoot}/w12-test-transformer-results.json, all three models.*.test.model`,
 `${dataRoot}/w12-test-structured-attention-results.json, all three models.*.test`,
 `${dataRoot}/w12-predictor-sc2-s3-results.json, models.predictor-seed*.dev.model, pretrained-seed*.dev.model and repeat_last`,
 'planning/archive/M1-history-20261206.md, experiment status and StarCraft pretraining result, 2026-12-05'
]});
await fs.writeFile(root+'/build/values.json',JSON.stringify({identity,transfer},null,2));
const image=await p.export({slide:s,format:'png',scale:1});await fs.writeFile(root+'/build/slide.png',new Uint8Array(await image.arrayBuffer()));
const candidatePath=root+'/build/candidate.pptx';await(await PresentationFile.exportPptx(p)).save(candidatePath);
await finalizePresentation({workspaceDir:root,candidatePath,finalPath:root+'/deliverable/project-results.pptx',pythonExecutable:runtime+'/python/python.exe',integrityValidatorPath:skill+'/container_tools/inspect_presentation_package_integrity.py',layoutValidatorPath:skill+'/container_tools/inspect_presentation_layout_geometry.py',layoutArgs:['--expected-slide-size-emu','12192000,6858000','--validate-bullet-geometry','--require-native-table-slide','1'],requestedSlideCount:1,fontPolicy:{basis:'design',families:['Arial']},requiredNativeTableOwnerSlides:[1],requiredNativeChartOwnerSlides:[],verifyArtifactToolImport:true,receiptPath:root+'/build/validation.json'});
console.log('Results slide ready');
