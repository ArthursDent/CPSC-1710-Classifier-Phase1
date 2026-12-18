// Deterministic, dependency-free Ridge Pass map bake. Run: node tools/generate_ridge_pass.js
// Only Ridge Pass files are written. Original Fronts sources remain unchanged.
const fs = require('fs');
const path = require('path');
const root = path.resolve(__dirname, '..');
const read = name => JSON.parse(fs.readFileSync(path.join(root, 'shared', name), 'utf8'));
const write = (name, value) => fs.writeFileSync(path.join(root, 'shared', name), JSON.stringify(value, null, 1) + '\n');
const map = read('two_site_map.json');
map.revision = 'ridge_pass_v5'; // Distinct central approaches on both sides.
map.provenance = {
 generator: 'tools/generate_ridge_pass.js',
 design: 'planning/ridge-pass-map.md',
 inherited_rear_economy: 'shared/two_site_map.json',
 inherited_source_audit: map.provenance.source_audit,
};
map.layout.status = 'implemented_ridge_pass';
map.layout.notes = ['Ridge Pass: one rear hub and forward outpost per faction; central economic objective; destroy enemy bases to win.'];
map.layout.sites = map.layout.sites.filter(s => s.id.endsWith('_north'));
for (const site of map.layout.sites) site.center[1] = 1750;
map.layout.capture_points = [[1415, 1750]];
map.layout.capture_sites = [{id:'ridge_center',center:[1415,1750],rules:'capture_rules',terrain:'ridge_pass'}];
map.layout.capture_rules.scope = 'ridge_center';
map.layout.capture_area_terrain = [];
map.layout.neutral_resource_areas = [];
const edit = map.placement.map_edit_20261126;
edit.mountains = [{proposed_mountain_extent_m: [925, -460, 1905, 660]}];
edit.woods_m = [];
edit.export_hubs = edit.export_hubs.filter(s => s.site.endsWith('_north'));
for (const hub of edit.export_hubs) {
 const x = hub.site.startsWith('blue') ? -3547.5 : 6377.5;
 hub.extent_m = [x-30,1645,x+30,1855];
}
for (const id of Object.keys(edit.added_base_oil_m)) if (id.endsWith('_south')) delete edit.added_base_oil_m[id];
map.placement.neutral_nodes = [];
map.placement.starting_rare_earth_relocation_option.edge_outcrops_by_site = {};
const hubs = map.placement.map_edit_20261127;
hubs.roads_m = hubs.roads_m.filter(r => r.site.endsWith('_north'));
hubs.rail_corridors_m = hubs.rail_corridors_m.filter(r => r.site.endsWith('_north'));
for (const road of hubs.roads_m) road.line_m = road.side === 'blue' ? [[-2731,1750],[-300,1750]] : [[5561,1750],[3130,1750]];
for (const rail of hubs.rail_corridors_m) rail.line_m = rail.side === 'blue' ? [[-2731,1810],[-300,1810]] : [[5561,1810],[3130,1810]];
hubs.clear_lines = [...hubs.roads_m.map(r => ({side:r.side,line_m:r.line_m,clear_m:55})), ...hubs.rail_corridors_m.map(r => ({side:r.side,line_m:r.line_m,clear_m:25}))];
// Keep the established rear hub resources and rear woodland, independent in the new definition.
write('ridge_pass_map.json', map);

const clamp = x => Math.max(0, Math.min(1, x));
const smooth = (a,b,x) => { const t=clamp((x-a)/(b-a)); return t*t*(3-2*t); };
function segment(x,y,a,b) {
 const dx=b[0]-a[0],dy=b[1]-a[1],t=clamp(((x-a[0])*dx+(y-a[1])*dy)/(dx*dx+dy*dy));
 return [Math.hypot(x-a[0]-t*dx,y-a[1]-t*dy),t];
}
const branches = [
 [[1415,100],[1100,520],[770,880],[400,1200]],
 [[1415,100],[1730,520],[2060,880],[2430,1200]],
 [[1415,100],[1415,-450],[1250,-1000]],
];
const hills = [
 {center_m:[-80,580],radii_m:[280,280],height_m:42,role:'blue_outpost_north'},
 {center_m:[2910,580],radii_m:[280,280],height_m:42,role:'red_outpost_north'},
 {center_m:[520,2620],radii_m:[620,480],height_m:30},
 {center_m:[2310,2620],radii_m:[620,480],height_m:30},
 {center_m:[1415,3300],radii_m:[730,520],height_m:36},
 {center_m:[-900,350],radii_m:[600,420],height_m:24},
 {center_m:[3730,350],radii_m:[600,420],height_m:24},
 {center_m:[-950,3150],radii_m:[650,540],height_m:27},
 {center_m:[3780,3150],radii_m:[650,540],height_m:27},
 {center_m:[390,2070],radii_m:[220,210],height_m:25},
 {center_m:[2440,2070],radii_m:[220,210],height_m:25},
 {center_m:[650,1250],radii_m:[270,250],height_m:32},
 {center_m:[2180,1250],radii_m:[270,250],height_m:32},
 {center_m:[350,3650],radii_m:[370,300],height_m:30},
 {center_m:[2480,3650],radii_m:[370,300],height_m:30},
 {center_m:[-1400,2300],radii_m:[360,280],height_m:24},
 {center_m:[4230,2300],radii_m:[360,280],height_m:24},
];
// Hill reshape 2026-12-13: smaller, flat-topped hills (20-30 m) with steep ~15-25 deg flanks, so crests give
// reverse-slope dead ground. Footprints shrink 20% except the outpost hills, whose distance is tuned.
for (const hill of hills) {
 hill.height_m = Math.round(Math.min(30, Math.max(20, hill.height_m*0.72)));
 if (!hill.role) hill.radii_m = hill.radii_m.map(r => Math.round(r*0.8));
}
const FLANK_M = 90; // Foot-to-shoulder width; 25 m over 90 m peaks near 23 deg in the smoothstep's middle.
const mirrorPoint = ([x,y]) => [2830-x,y];
// SVG V2 annotation footprints, converted from sheet pixels to layout metres.
const coverHills = [
 [[562,1533],[43,146],24], [[698,1934],[46,162],24],
 [[-584,1552],[46,162],24], [[-915,1923],[46,162],24],
 [[466,2060],[40,123],24], [[850,1566],[33,126],24],
 [[-290,2580],[312,80],48], [[58,1185],[368,63],38],
 [[-2555,1322],[54,231],24], [[-2254,2321],[46,313],24],
].flatMap(([center_m,radii_m,flank_m]) => [center_m,mirrorPoint(center_m)].map(centre => ({
 center_m:centre,radii_m,height_m:10,flank_m,
})));
const southWest = [[300,1850],[300,2185],[545,2270],[650,2250]];
const formerSouthWest = [southWest[0],southWest.at(-1)];
const formerSouthGrades = [formerSouthWest,formerSouthWest.map(mirrorPoint)];
const segments = line => line.slice(1).map((end,i) => [line[i],end]);
// A continuous crest separates the northern infantry approach from the central lane.
// It tapers toward the objective so the moving squad has to cross open ground at the end.
const westFold = [[690,1560],[850,1550],[1040,1550],[1210,1525]];
const westBypassExit = [[1080,2250],[1270,2030],[1415,1750]];
const centerFolds = [...segments(westFold), ...segments(westFold.map(mirrorPoint))];
const bypassExits = [...segments(westBypassExit), ...segments(westBypassExit.map(mirrorPoint))];
const roads = [...hubs.roads_m.map(r=>r.line_m), [[0,1750],[1415,1750]], [[1415,1750],[2830,1750]],
 ...segments(southWest), [[650,2250],[2180,2250]], ...segments(southWest.map(mirrorPoint))];
const pads = [...hubs.hubs.map(h=>[...h.center,300]), ...map.layout.sites.map(s=>[...s.center,300])];
const woods = [
 [[-390,490],[-160,440],[130,510],[220,720],[120,1000],[-220,1100],[-420,920]],
 [[3220,490],[2990,440],[2700,510],[2610,720],[2710,1000],[3050,1100],[3250,920]],
 [[600,2700],[850,2580],[1080,2730],[1120,2960],[870,3070],[590,2960]],
 [[2230,2700],[1980,2580],[1750,2730],[1710,2960],[1960,3070],[2240,2960]],
 [[560,390],[730,290],[950,480],[920,730],[750,860],[540,690]],
 [[2270,390],[2100,290],[1880,480],[1910,730],[2080,860],[2290,690]],
 [[170,1150],[340,1040],[520,1190],[510,1420],[290,1480],[140,1340]],
 [[2660,1150],[2490,1040],[2310,1190],[2320,1420],[2540,1480],[2690,1340]],
 [[60,2160],[270,2070],[480,2220],[430,2440],[190,2510],[20,2350]],
 [[2770,2160],[2560,2070],[2350,2220],[2400,2440],[2640,2510],[2810,2350]],
 [[-1360,2220],[-1140,2110],[-900,2260],[-910,2500],[-1190,2590],[-1390,2450]],
 [[4190,2220],[3970,2110],[3730,2260],[3740,2500],[4020,2590],[4220,2450]],
 [[150,3470],[400,3390],[620,3540],[590,3780],[310,3870],[100,3680]],
 [[2680,3470],[2430,3390],[2210,3540],[2240,3780],[2520,3870],[2730,3680]],
];
// More woodland (user, 2026-12-14): irregular groves flanking the main lane (y = 1750) and filling the rear, kept 170+ m
// off the roads, the outpost pad and the hub. Blue's side is listed once and mirrored about x = 1415; groves with
// a south twin (y' = 3500 - y) are listed with `south`.
function grove(cx,cy,rx,ry,seed) {
 const pts=[];
 for(let i=0;i<7;i++) { const a=Math.PI*2*i/7+seed, k=1+0.22*Math.sin(3*a+seed*2.1)+0.1*Math.cos(5*a+seed);
  pts.push([Math.round(cx+Math.cos(a)*rx*k),Math.round(cy+Math.sin(a)*ry*k)]); }
 return pts;
}
const mirror = poly => poly.map(mirrorPoint).reverse();
const extra = [
 [-1750,1250,170,130],[-1750,2250,170,130],[-1100,1150,150,120],[-1100,2400,150,120],[-2100,950,140,110],[-2100,2550,140,110],
 [-700,1250,140,100],[-700,2250,140,100],[200,1350,110,90],[1150,1380,130,100],[1000,2020,130,90],[1250,2550,140,100],[-300,2700,160,120],
 [-1300,-250,200,140,'south'],[-700,-650,170,120,'south'],[700,-300,150,110],[600,3900,170,120],[1100,4100,150,110],
];
extra.forEach(([cx,cy,rx,ry,twin],i) => {
 for (const [x,y] of twin ? [[cx,cy],[cx,3500-cy]] : [[cx,cy]]) { const g=grove(x,y,rx,ry,i*1.7+(y===cy?0:0.9)); woods.push(g,mirror(g)); }
});
// Existing grove IDs from the SVG are 1-based; each edited western grove's partner follows it.
const groveEdits = {
 13:[[617,3290],[557,3710],[-6,3867],[-427,3535],[-327,3168],[175,3028]],
 33:[[1237,1219],[1340,1322],[1230,1390],[1135,1410],[1060,1370],[988,1435],[900,1420],[812,1381],[888,1257],[1018,1108]],
 // Keep trees behind the rounded shoulder of the southern bypass exit.
 35:[[1270,1960],[1205,2050],[1090,2110],[927,2047],[876,1952],[1080,1915],[1210,1895]],
 37:[[1238,2562],[1067,2649],[835,2583],[875,2423],[979,2284],[1200,2338],[1420,2434]],
 39:[[-385,2975],[-484,2767],[-272,2667],[-63,2576],[33,2772],[52,2988],[-181,3016]],
 41:[[-1146,-761],[-511,-669],[-765,-327],[-1218,-108],[-1740,-267],[-1981,-554],[-1744,-904]],
 45:[[511,-111],[-82,31],[-596,-38],[-864,-339],[-585,-633],[-26,-788],[193,-448]],
 47:[[-333,4705],[-1360,4683],[-1296,4266],[-1385,3816],[-314,3865],[413,4085],[420,4474]],
 49:[[396,-367],[293,-699],[321,-1119],[589,-1149],[845,-1005],[755,-609],[662,-176]],
 53:[[1580,3842],[1461,4317],[1332,4714],[858,4658],[473,4396],[624,3977],[1030,3859]],
};
for (const [id,polygon] of Object.entries(groveEdits)) {
 woods[id-1]=polygon;
 woods[id]=mirror(polygon);
}
const width=1000,height=600,cell=10,cells=width*height;
const bytes=Buffer.alloc(cells*5);
for(let iy=0;iy<height;iy++) for(let ix=0;ix<width;ix++) {
 const x=(ix+.5)*cell-3585,y=(iy+.5)*cell-1250;
 const symmetricX=Math.abs(x-1415);
 // Mean ground sits at the 6 m pad/lane height, so flattened lanes do not stand on embankments.
 let relief=6+2*Math.cos(symmetricX/290)*Math.sin(y/330)+1.5*Math.cos(symmetricX/135+y/200);
 const mountainR=Math.hypot((x-1415)/570,(y-100)/660);
 let mountain=230*Math.pow(Math.max(0,1-mountainR),1.15)*(1+.08*Math.sin(symmetricX/47));
 relief=Math.max(relief,mountain);
 for(const branch of branches) for(let j=0;j<branch.length-1;j++) {
  const [d,t]=segment(x,y,branch[j],branch[j+1]);
  const along=(j+t)/(branch.length-1),crest=190*(1-along)+24*along;
  relief=Math.max(relief,crest*Math.exp(-d/(100+30*along))*(1-smooth(240,420,d)));
 }
 for(const hill of hills) {
  // Lobed outline, mirrored about x = 1415 so Blue and Red hills stay identical.
  const dx=hill.center_m[0]===1415?Math.abs(x-1415):(hill.center_m[0]<1415?1:-1)*(x-hill.center_m[0]),dy=y-hill.center_m[1];
  const seed=Math.abs(hill.center_m[0]-1415)*0.013+hill.center_m[1]*0.007,angle=Math.atan2(dy,dx);
  const lobe=1+0.13*Math.sin(3*angle+seed)+0.07*Math.sin(5*angle+2.3*seed);
  const r=Math.hypot(dx/hill.radii_m[0],dy/hill.radii_m[1])/lobe;
  if(r>=1) continue;
  const inside=(1-r)*(hill.radii_m[0]+hill.radii_m[1])/2; // Approximate metres in from the hill's foot.
  relief += hill.height_m*smooth(0,FLANK_M,inside)*(0.87+0.13*(1-r*r)); // Plateau with a slight crown for a crest line.
 }
 let preserve=1;
 for(const [px,py,r] of pads) preserve=Math.min(preserve,smooth(r,r+70,Math.max(Math.abs(x-px),Math.abs(y-py))));
 preserve=Math.min(preserve,smooth(115,230,Math.hypot(x-1415,y-1750)));
 for(const road of roads) preserve=Math.min(preserve,smooth(55,110,segment(x,y,...road)[0]));
 for(const lane of bypassExits) preserve=Math.min(preserve,smooth(28,65,segment(x,y,...lane)[0]));
 let resourcePad=1, coverPad=1;
 for(const resource of hubs.resources) {
  const d=Math.hypot(x-resource.position_m[0],y-resource.position_m[1]);
  resourcePad=Math.min(resourcePad,smooth(105,155,d));
  coverPad=Math.min(coverPad,smooth(80,105,d));
 }
 // Keep the old grade as the foot of the new cover hill, so rerouting the lane
 // doesn't also expose a second crest from the older hill under the graded strip.
 let formerGrade=1;
 for(const road of formerSouthGrades) formerGrade=Math.min(formerGrade,smooth(55,110,segment(x,y,...road)[0]));
 relief=6+(relief-6)*Math.min(preserve,resourcePad,formerGrade);
 for(const hill of coverHills) {
  const [rx,ry]=hill.radii_m;
  const r=Math.hypot((x-hill.center_m[0])/rx,(y-hill.center_m[1])/ry);
  if(r>=1) continue;
  // Use the short radius to keep the sides steep on the long, narrow folds.
  const inside=(1-r)*Math.min(rx,ry);
  relief+=hill.height_m*smooth(0,hill.flank_m,inside)*Math.min(preserve,coverPad);
 }
 let foldDistance=Infinity;
 for(const fold of centerFolds) foldDistance=Math.min(foldDistance,segment(x,y,...fold)[0]);
 // Use the higher crest where authored relief already exists to avoid adding steep steps.
 const foldHeight=6+19*(1-smooth(12,78,foldDistance));
 relief=Math.max(relief,6+(foldHeight-6)*Math.min(preserve,coverPad));
 const index=iy*width+ix;
 bytes.writeFloatLE(relief,index*4);
 bytes[cells*4+index]=Math.round(clamp((relief-6)/65)*254);
}
fs.writeFileSync(path.join(root,'shared/ridge_pass_terrain.bin'),bytes);
write('ridge_pass_terrain.json',{
 option:'ridge_pass',cell_m:cell,size:[width,height],capture_pad_height_m:6,
 mountain_peak_m:[1415,100],ridges_m:branches,outpost_hills:hills.slice(0,2),
 hills_m:[...hills,...coverHills],micro_blue_m:[],woods_m:woods,
 notes:'A continuous northern fold screens the infantry approach. The central lane stays flat and exposed. The southern vehicle bypass has a graded exit to the objective.'
});
console.log('Wrote independent Ridge Pass definition, height/kind grid and terrain metadata.');
