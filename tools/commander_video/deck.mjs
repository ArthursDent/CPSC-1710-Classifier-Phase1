import fs from 'node:fs/promises';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
const runtime='C:/Users/Andrew/.cache/codex-runtimes/codex-primary-runtime/dependencies';
process.env.RUNTIME_NODE_MODULES=runtime+'/node/node_modules';
process.env.RUNTIME_NODE=runtime+'/node/bin/node.exe';
const skill='C:/Users/Andrew/.codex/plugins/cache/openai-primary-runtime/presentations/26.1130.10127/skills/presentations';
const {Presentation,PresentationFile}=await import(pathToFileURL(runtime+'/node/node_modules/@oai/artifact-tool/dist/artifact_tool.mjs'));
const {makeSpeakerNotesParagraphs,finalizePresentation}=await import(pathToFileURL(skill+'/container_tools/artifact_tool_utils.mjs'));
const {defineLayoutSlot,fillLayoutSlot,addSlideNumber}=await import(pathToFileURL(skill+'/container_tools/native_layout_slots.mjs'));
const root=path.resolve('outputs/commander-transformer-deck');
const build=root+'/build';
await fs.mkdir(build,{recursive:true}); await fs.mkdir(root+'/deliverable',{recursive:true});
const C={bg:'#0a1325',panel:'#14253d',white:'#eef4ff',muted:'#9db0cc',teal:'#48e0c4',blue:'#69a8ff',purple:'#b095ff',gold:'#ffc675'};
const accents=[C.teal,C.blue,C.purple,C.gold];
const family='Arial';
const p=Presentation.create({slideSize:{width:1280,height:720}});
const master=p.masters.add('Commander body');
const layout=p.layouts.add('Commander explanation');layout.setParentLayoutId(master.id);
const titleSlot=defineLayoutSlot(layout,{name:'Title',type:'title',index:0,position:{left:52,top:42,width:1176,height:65},style:{fontFamily:family,fontSize:'32pt',bold:true,color:C.white,insets:0}});
const subtitleSlot=defineLayoutSlot(layout,{name:'Subtitle',type:'subtitle',index:1,position:{left:52,top:118,width:1160,height:58},style:{fontFamily:family,fontSize:'17pt',color:C.muted,insets:0}});
addSlideNumber(master,{position:{left:1190,top:672,width:40,height:24},style:{fontFamily:family,fontSize:'11pt',color:C.muted}});
const source='C:/dev/neural-network-practice/neural_network_practice_codex.py, SmallTransformerClassifier and train_loop';
function rect(s,x,y,w,h,fill=C.panel,name='Diagram',outline){return s.shapes.add({geometry:'rect',name,position:{left:x,top:y,width:w,height:h},fill,line:{fill:outline??'none',width:outline?1.5:0}});}
function txt(s,x,y,w,h,value,size=18,color=C.white,bold=false,name='Explanation'){
 const sh=rect(s,x,y,w,h,'none',name);sh.text=value;sh.text.style={fontFamily:family,fontSize:`${size}pt`,color,bold,insets:0,verticalAlignment:'top'};return sh;
}
function link(s,a,b,color=C.teal,from='right',to='left',arrow=true){return s.shapes.connect(a,b,{kind:'straight',fromSide:from,toSide:to,line:{fill:color,width:1.5},tail:{type:arrow?'triangle':'none'}});}
function circle(s,x,y,r,c=C.teal){return s.shapes.add({geometry:'ellipse',name:'Neural node',position:{left:x-r,top:y-r,width:r*2,height:r*2},fill:c,line:{fill:'none',width:0}});}
function grid(s,x,y,rows,cols,cell=20,causal=false,seed=0){for(let r=0;r<rows;r++)for(let c=0;c<cols;c++){
 const v=(Math.sin(r*2.2+c*1.7+seed)+1)/2;
 const fill=causal&&c>r?'#1b293e':`#${[40+30*v,100+110*v,145+70*v].map(n=>Math.round(n).toString(16).padStart(2,'0')).join('')}`;
 rect(s,x+c*cell,y+r*cell,cell-3,cell-3,fill,'Illustrative embedding value');}}
function notes(s,cues,sources=[source]){s.speakerNotes.text=makeSpeakerNotesParagraphs({cues,sources});}
function slide(title,subtitle,cues){const s=p.slides.add({layoutId:layout.id});s.background.fill=C.bg;fillLayoutSlot(s,titleSlot,title);fillLayoutSlot(s,subtitleSlot,subtitle);notes(s,cues);txt(s,52,671,1090,22,'Illustrative decisions and activations. Architecture follows your small transformer.',10,C.muted,false,'Source footnote');return s;}
function callout(s,value){rect(s,52,580,1176,65,C.panel);txt(s,72,596,1136,44,value,18,C.teal);}
function block(s,x,y,w,label,detail,c=C.teal){const a=rect(s,x,y,w,132,C.panel,label,c);txt(s,x+16,y+20,w-32,37,label,21,c,true,'Panel heading');txt(s,x+16,y+68,w-32,50,detail,17);return a;}

// Cover keeps the video's visual language, with an editable neural motif.
{
 const s=p.slides.add();s.background.fill=C.bg;
 txt(s,58,82,630,34,'MODERN DRONE RTS',16,C.teal,true);
 txt(s,58,180,720,175,'From commander decisions\nto a transformer prediction',42,C.white,true,'Title');
 txt(s,58,395,645,112,'Embeddings, a six-decision window, attention and the training loop',23,C.muted,false,'Subtitle');
 const layers=[];for(let k=0;k<3;k++){layers.push([]);for(let j=0;j<9;j++)layers[k].push(circle(s,850+k*135,180+j*43,8,accents[k]));}
 for(let k=0;k<2;k++)for(let j=0;j<9;j++)for(let n=0;n<9;n++)if((j+n)%3===0)link(s,layers[k][j],layers[k+1][n],'#2a4860','right','left',false);
 txt(s,58,625,680,42,'SmallTransformerClassifier',18,C.teal);
 notes(s,['Introduce the research question: can a window of commander behavior identify the model that made the choices?','This deck converts the explanatory video into editable diagrams. Example activations do not come from a trained checkpoint.']);
}
{
 const s=slide('A decision window identifies the commander','The classifier learns patterns across six choices and their recorded situations',['An isolated attack order may look similar across commanders. The sequence gives the classifier timing and context.','Commander identity is the training target and never part of the decision features.']);
 const items=[['Decision','Chosen order + context'],['Embedding','32 learned values'],['Window','6 decisions + CLS'],['Transformer','4 attention heads']];
 const blocks=items.map(([a,b],i)=>block(s,52+i*300,270,270,a,b,accents[i]));blocks.slice(0,-1).forEach((a,i)=>link(s,a,blocks[i+1]));
 callout(s,'Output: scores for four commander identities in the main experiment');
}
{
 const s=slide('Encode the order together with its situation','Example: an attack order aimed at the north objective',['StructuredEncoder summarizes available choices, the observation and chosen orders for each decision.','It uses entity IDs for joins and excludes commander labels, free prose and post-decision execution outcomes.','Fit vocabularies and the scaler on training data only.'],);
 const a=block(s,52,235,330,'Recorded decision','Attack north objective\nOwn units and enemy reports',C.blue);
 const b=block(s,474,235,330,'StructuredEncoder','Counts, positions, economy\nLegal choices and timing',C.teal);
 const c=block(s,897,235,330,'StandardScaler','Training-fitted scaling\nNormalized vector x_t',C.purple);link(s,a,b);link(s,b,c);
 txt(s,55,425,1140,84,'One decision becomes D numeric features. The same feature definitions apply to every step.',23);
 callout(s,'x_t has shape [D]. D depends on the training-fitted feature vocabulary.');
}
{
 const s=slide('Project each decision into 32 learned values','Add a learned position vector to preserve the order of decisions',['The input projection is a learned linear layer rather than a word-token embedding lookup.','The transformer applies this projection to each row in the six-step window.','D is the feature width. W_in maps D features to the model width of 32.']);
 const inputs=Array.from({length:10},(_,i)=>circle(s,165,236+i*27,8,C.blue));
 const outputs=Array.from({length:32},(_,i)=>circle(s,590+Math.floor(i/16)*45,220+(i%16)*18,5,C.teal));
 for(let i=0;i<inputs.length;i++)for(let j=0;j<outputs.length;j++)if((i+j)%3===0)link(s,inputs[i],outputs[j],'#284958','right','left',false);
 txt(s,52,185,280,34,'D feature inputs',19,C.blue,true,'Panel heading');txt(s,490,185,300,34,'32 output nodes',19,C.teal,true,'Panel heading');
 grid(s,900,256,4,8,30);txt(s,900,410,300,74,'+ position p_t\n32 values per decision',20,C.purple);
 callout(s,'e_t = W_in x_t + b_in + p_t');
}
{
 const s=slide('Six decisions form a window of 32-wide rows','Append a learned CLS token in the seventh position',['Read the six rows from top to bottom as successive commander decisions.','The CLS token is a learned summary token at the end, so causal attention permits it to read every decision.','Full windows have seven tokens. A padding mask excludes absent steps.']);
 const actions=['Scout','Produce','Move','Hold','Attack','Withdraw','CLS'];
 for(let i=0;i<7;i++){txt(s,55,202+i*47,220,35,`${i+1}   ${actions[i]}`,19,i===6?C.purple:C.white,i===6);grid(s,285,205+i*47,1,32,20,false,i);}
 txt(s,990,251,230,70,'6 × 32\ndecision values',22,C.teal,true);txt(s,990,465,230,70,'1 × 32\nsummary token',22,C.purple,true);
 callout(s,'Encoder input shape: [batch, 7, 32]');
}
{
 const s=slide('Four attention heads compare the token rows','Each head has an 8-dimensional query, key and value representation',['Attention first projects the 32-wide representations into Q, K and V.','Each head learns its own comparisons. These illustrative heatmaps do not assign fixed tactical roles to the heads.','Rows are queries and columns are keys. The masked upper triangle blocks future tokens.','All four 8-wide head outputs concatenate into 32 values, followed by an output projection.']);
 for(let h=0;h<4;h++){let x=60+h*303;txt(s,x,204,260,36,`Head ${h+1}    d_head = 8`,20,accents[h],true,'Panel heading');grid(s,x+24,270,7,7,29,true,h*2);txt(s,x,495,270,36,'Past and self allowed',17,C.muted);}
 callout(s,'A = softmax(QKᵀ / √8 + causal mask)          Head output = A V');
}
{
 const s=slide('One encoder block processes all seven tokens','Attention mixes rows. The feed-forward network transforms each row separately',['This implementation uses post-normalization: each residual sum is followed by LayerNorm.','The residual paths retain the input to each sublayer.','Dropout probability is 0.2 during training and zero during evaluation.']);
 const a=block(s,52,270,260,'Attention','4 heads, merged to 32',C.teal);
 const b=block(s,362,270,260,'Add + LayerNorm','Attention residual',C.blue);
 const c=block(s,672,270,260,'Feed-forward','32, 64, 32 with GELU',C.purple);
 const e=block(s,982,270,246,'Add + LayerNorm','FFN residual',C.gold);
 link(s,a,b);link(s,b,c);link(s,c,e);
 const sa=rect(s,65,225,3,3,'none');const sb=rect(s,490,225,3,3,'none');link(s,sa,sb,C.muted,'right','left',false);link(s,sa,a,C.muted,'bottom','top',false);link(s,sb,b,C.muted,'bottom','top');
 txt(s,155,184,430,30,'Residual path',16,C.muted);
 const sc=rect(s,685,460,3,3,'none');const sd=rect(s,1100,460,3,3,'none');link(s,sc,sd,C.muted,'right','left',false);link(s,c,sc,C.muted,'bottom','top',false);link(s,sd,e,C.muted,'top','bottom');txt(s,780,477,330,30,'Residual path',16,C.muted);
 callout(s,'One encoder layer, model width 32, training dropout 0.2');
}
{
 const s=slide('The hidden layer uses 64 GELU nodes','The same 32, 64, 32 network acts independently on each token',['Each column contains every node in the stated layer. Lines show a subset of connections for readability.','GELU gates values smoothly and permits a small negative output.','Training also applies dropout in this network. The formula here omits dropout to show its learned transformations.']);
 const sets=[];for(const [k,n] of [32,64,32].entries()){sets[k]=[];for(let j=0;j<n;j++)sets[k].push(circle(s,90+k*345+Math.floor(j/16)*24,235+(j%16)*18,4.5,accents[k]));txt(s,70+k*345,190,290,32,`${n} ${['input','hidden','output'][k]} nodes`,20,accents[k],true,'Panel heading');}
 for(let k=0;k<2;k++)for(let a=0;a<sets[k].length;a++)for(let b=0;b<sets[k+1].length;b++)if((a*3+b)%19===0)link(s,sets[k][a],sets[k+1][b],'#274352','right','left',false);
 txt(s,1010,243,210,40,'GELU(x)',25,C.gold,true);txt(s,1010,313,210,130,'Smooth\nnonlinear\nactivation',20,C.muted);
 callout(s,'FFN(h) = W₂ GELU(W₁h + b₁) + b₂');
}
{
 const s=slide('The final CLS row produces commander scores','LayerNorm and a linear classifier map 32 values to four class logits',['The code selects hidden[:, -1], which is the final CLS token.','Softmax converts logits to probabilities for display. The model forward function returns logits.','The four generic labels stand for the experiment’s commander classes. Probabilities here are illustrative.']);
 const a=block(s,52,265,280,'Final CLS row','32 contextual values',C.purple);const b=block(s,412,265,280,'Classifier head','LayerNorm + Linear(32, 4)',C.teal);link(s,a,b);
 const probs=[.12,.68,.08,.12];for(let i=0;i<4;i++){const y=207+i*80;txt(s,800,y,240,30,`Commander ${String.fromCharCode(65+i)}`,17,accents[i],true);rect(s,800,y+34,300,19,C.panel);rect(s,800,y+34,300*probs[i],19,accents[i]);txt(s,1125,y+22,100,34,`${Math.round(probs[i]*100)}%`,20);}
 callout(s,'The classification target is the commander identity behind the six decisions.');
}
{
 const s=slide('Cross-entropy trains the whole network','The known commander label supplies feedback during training',['CrossEntropyLoss consumes logits and performs the equivalent of log-softmax internally.','The displayed loss is for one illustrative example with p(true class) = 0.68.','The actual training loop weights examples so each commander-run contributes equal total weight, then normalizes within each minibatch.','Backpropagation computes gradients. AdamW applies the weight updates. Evaluation uses the forward path only.']);
 const a=block(s,52,270,320,'Prediction','p(Commander B) = 0.68',C.teal);const b=block(s,477,270,320,'Cross-entropy','−ln(0.68) ≈ 0.386',C.gold);const c=block(s,902,270,326,'AdamW','Update learned weights',C.purple);link(s,a,b,C.gold);link(s,b,c,C.purple);
 txt(s,477,204,600,36,'Known label: Commander B',20,C.gold,true);
 const l=rect(s,125,474,2,2,'none');const r=rect(s,1120,474,2,2,'none');link(s,r,l,C.purple,'left','right');txt(s,342,490,710,40,'Backpropagation through every learned layer',21,C.purple);
 callout(s,'Prediction ends at class scores. Loss and weight updates occur during training.');
}
for(const [i,s] of p.slides.items.entries()){
 console.log(`Rendering ${i+1}/${p.slides.items.length}`);
 const blob=await p.export({slide:s,format:'png',scale:1});await fs.writeFile(`${build}/slide-${String(i+1).padStart(2,'0')}.png`,new Uint8Array(await blob.arrayBuffer()));
}
const candidatePath=build+'/candidate.pptx';await(await PresentationFile.exportPptx(p)).save(candidatePath);
console.log('Draft exported');
await finalizePresentation({workspaceDir:root,candidatePath,finalPath:root+'/deliverable/commander-transformer.pptx',pythonExecutable:runtime+'/python/python.exe',integrityValidatorPath:skill+'/container_tools/inspect_presentation_package_integrity.py',layoutValidatorPath:skill+'/container_tools/inspect_presentation_layout_geometry.py',layoutArgs:['--expected-slide-size-emu','12192000,6858000','--validate-bullet-geometry'],fontPolicy:{basis:'design',families:[family]},requiredNativeChartOwnerSlides:[],requiredNativeTableOwnerSlides:[],verifyArtifactToolImport:true,receiptPath:build+'/validation.json'});
console.log('Final deck ready');
