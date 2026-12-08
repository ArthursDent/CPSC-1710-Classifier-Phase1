"""Render a captioned explainer of SmallTransformerClassifier, without training.

Run with Pillow, then run the emitted encode.py using Blender --background --python.
All activations and example decisions are illustrative, not checkpoint measurements.
"""
from pathlib import Path
import ast
import json
import math
import sys
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'outputs/commander-transformer-video'
FRAMES = OUT / 'frames'
W, H, FPS, SECONDS = 1280, 720, 12, 108
BG = '#0a1325'
PANEL = '#111f35'
WHITE = '#eef4ff'
MUTED = '#9db0cc'
TEAL = '#48e0c4'
BLUE = '#69a8ff'
PURPLE = '#b095ff'
GOLD = '#ffc675'
COLORS = [TEAL, BLUE, PURPLE, GOLD]
FONT = Path('C:/Windows/Fonts/segoeui.ttf')
BOLD = Path('C:/Windows/Fonts/segoeuib.ttf')
FONTS = {}


def font(size, bold=False):
    key = (size, bold)
    if key not in FONTS:
        FONTS[key] = ImageFont.truetype(str(BOLD if bold else FONT), size)
    return FONTS[key]


def text(x, y, value, size=22, color=WHITE, bold=False):
    d.text((x, y), str(value), font=font(size, bold), fill=color)


def box(x, y, w, h, color=PANEL, outline=None, radius=16):
    d.rounded_rectangle((x, y, x+w, y+h), radius, fill=color, outline=outline, width=2)


def line(a, b, color=MUTED, width=2):
    d.line((a, b), fill=color, width=width)


def arrow(a, b, color=TEAL, phase=None):
    line(a, b, color, 3)
    angle = math.atan2(b[1]-a[1], b[0]-a[0])
    d.polygon([b, (b[0]-13*math.cos(angle-.5), b[1]-13*math.sin(angle-.5)),
               (b[0]-13*math.cos(angle+.5), b[1]-13*math.sin(angle+.5))], fill=color)
    if phase is not None:
        p = phase % 1
        x, y = a[0]+(b[0]-a[0])*p, a[1]+(b[1]-a[1])*p
        d.ellipse((x-6, y-6, x+6, y+6), fill=WHITE)


def node(x, y, r=6, color=TEAL):
    d.ellipse((x-r, y-r, x+r, y+r), fill=color)


def heat(x, y, rows, cols, cell=15, seed=0, causal=False, phase=0):
    for r in range(rows):
        for c in range(cols):
            val = .2 + .8*(.5+.5*math.sin(r*2.2+c*1.7+seed))
            color = (int(30+35*val), int(65+140*val), int(100+95*val))
            if causal and c > r:
                color = (24, 34, 52)
            d.rounded_rectangle((x+c*cell, y+r*cell, x+(c+1)*cell-3, y+(r+1)*cell-3), 2, fill=color)
    if phase:
        r = min(rows-1, int(phase*rows) % rows)
        d.rectangle((x-3, y+r*cell-2, x+cols*cell, y+(r+1)*cell-1), outline=TEAL, width=2)


TITLES = [
    'A decision becomes a pattern', '01 / Encode the decision',
    '02 / Learn a 32-number embedding', '03 / Build the six-decision window',
    '04 / Four heads compare the sequence', '05 / Inside the transformer block',
    '06 / Hidden nodes + GELU activation', '07 / Read the commander signature',
    '08 / Loss teaches the network',
]
CAPTIONS = [
    ['Your classifier asks: which commander model produced this decision pattern?',
     'Follow an illustrative attack order from its recorded context to a commander prediction.',
     'Architecture follows your SmallTransformerClassifier. Values and weights are illustrative.'],
    ['Each step combines the chosen orders with the situation and available choices.',
     'StructuredEncoder builds counts, timing, economy, unit, report and order summaries.',
     'Training-fitted StandardScaler normalizes features. Model identity stays outside the input.'],
    ['A learned linear projection maps each normalized decision vector from D features to 32 values.',
     'Every output node mixes the input features using learned weights and a bias.',
     'A learned position vector is added so the network can distinguish decision order.'],
    ['Six chronological decisions become six rows of 32 numbers; projection is applied to every row.',
     'A learned CLS token is appended as row seven, with its own learned position vector.',
     'The full encoder input is [batch, 7, 32]. Padding is masked when steps are absent.'],
    ['Each head projects the 32-wide tokens into queries, keys and values, with 8 values per head.',
     'Softmax(QK^T / sqrt(8) + mask) weights the value vectors; future positions are blocked.',
     'Four head outputs concatenate to 32 values, then pass through an output projection.'],
    ['Your model contains one encoder block. Attention mixes information across visible tokens.',
     'Residual additions and LayerNorm follow attention, then the feed-forward network.',
     'Dropout is 0.2 during training and disabled during prediction. All seven rows pass through.'],
    ['The same feed-forward network processes each token independently: 32 -> 64 -> 32.',
     'The 64 hidden nodes use GELU, a smooth nonlinear activation that gates each value.',
     'Connections and node brightness are schematic; they do not show a trained checkpoint.'],
    ['The final CLS row can attend to all six decisions, summarizing the window.',
     'A final LayerNorm and linear classifier turn its 32 values into four commander logits.',
     'Softmax displays class probabilities. The output identifies a commander, not the next order.'],
    ['During training, compare logits with the recorded commander label using cross-entropy.',
     'Backpropagation computes gradients; AdamW updates projection, attention and other weights.',
     'Prediction uses only the forward path. Labels, loss and weight updates belong to training.'],
]


def render(frame):
    global d
    image = Image.new('RGB', (W, H), BG)
    d = ImageDraw.Draw(image)
    t = frame/FPS
    scene, u = min(8, int(t//12)), (t % 12)/12
    for x in range(0, W, 40):
        line((x, 120), (x, 575), '#101c30', 1)
    text(44, 23, 'MODERN DRONE RTS   /   COMMANDER IDENTITY', 17, TEAL, True)
    text(44, 56, TITLES[scene], 37, bold=True)
    text(1020, 30, 'SCHEMATIC VALUES', 15, MUTED)
    phase = t*.65
    if scene == 0:
        labels = [('DECISION', 'Attack objective'), ('EMBEDDING', '32 learned values'),
                  ('WINDOW', '6 decisions + CLS'), ('TRANSFORMER', '4 attention heads')]
        for i, (label, detail) in enumerate(labels):
            x = 45+i*310
            box(x, 218, 265, 240, outline=COLORS[i])
            text(x+20, 239, label, 22, COLORS[i], True)
            if i == 0:
                for k in range(4): node(x+48+k*42, 325+18*math.sin(k), 10, BLUE)
                arrow((x+55, 380), (x+200, 322), TEAL, phase)
            elif i == 1: heat(x+50, 295, 4, 8, 21, phase=u)
            elif i == 2: heat(x+45, 286, 7, 12, 14, phase=u)
            else:
                for j in range(4):
                    node(x+43+j*57, 336, 17, COLORS[j])
            text(x+20, 415, detail, 19, MUTED)
            if i < 3: arrow((x+269, 337), (x+301, 337), TEAL, phase)
        text(45, 503, 'From a tactical choice to a learned signature of decision-making.', 26)
    elif scene == 1:
        box(45, 155, 370, 370, outline=BLUE)
        text(68, 178, 'RECORDED STEP / EXAMPLE', 21, BLUE, True)
        for i, v in enumerate(['Order: attack', 'Target: north objective', 'Own units + enemy reports', 'Gold + legal action offers', 'Time + previous-step gap']):
            text(68, 229+i*51, v, 22)
        arrow((432, 335), (521, 335), TEAL, phase)
        box(540, 155, 325, 370)
        text(563, 180, 'STRUCTURED FEATURES', 21, TEAL, True)
        for i,v in enumerate(['order_attack_count       1', 'order_count                  1', 'normalized target delta', 'unit/report statistics', 'economy + timing']): text(563, 235+i*48, v, 21, MUTED)
        arrow((883,335), (947,335), TEAL, phase)
        heat(981, 220, 12, 8, 22, phase=u)
        text(957, 158, 'NORMALIZE', 21, TEAL, True)
        text(959, 504, 'x_t in R^D', 24)
    elif scene == 2:
        text(62, 158, 'NORMALIZED FEATURES', 20, BLUE, True)
        text(475, 158, 'LEARNED LINEAR PROJECTION', 20, TEAL, True)
        text(976, 158, '32-D EMBEDDING', 20, PURPLE, True)
        for a in range(12):
            for b in range(16):
                line((182, 220+a*22), (661, 205+b*18), '#1c3d50' if (a+b)%4 else '#326a73', 1)
        for a in range(12): node(182,220+a*22,8,BLUE)
        for b in range(32): node(630+(b//16)*62,205+(b%16)*18,6,COLORS[(b+int(t*2))%4])
        arrow((738, 348), (916,348), PURPLE, phase)
        heat(971,230,4,8,26,phase=u)
        text(449, 522, 'e_t = W_in x_t + b_in + p_t', 30, TEAL, True)
        text(62, 511, 'Input nodes shown in part', 18,MUTED)
        text(960, 385, '+ learned position p_t',20,PURPLE)
    elif scene == 3:
        actions = ['scout', 'produce', 'move', 'hold', 'attack', 'withdraw', 'CLS']
        reveal = min(7, 1+int(u*11))
        for i in range(7):
            y = 163+i*49
            color = PURPLE if i==6 else TEAL
            text(62,y+2, f'{i+1:02d}   {actions[i]}',22,color if i<reveal else MUTED)
            for j in range(32):
                v = .5+.5*math.sin(i*3+j*.8)
                c = (int(35+40*v), int(85+110*v), int(125+85*v)) if i<reveal else '#16243a'
                box(290+j*20,y,16,32,c,radius=3)
        text(995,185,'6 x 32',31,TEAL,True)
        text(995,232,'decisions',22,MUTED)
        text(995,420,'1 x 32',31,PURPLE,True)
        text(995,467,'summary token',22,MUTED)
        text(293, 532, 'TIME ORDER  ->   + POSITION EMBEDDINGS',20,TEAL,True)
    elif scene == 4:
        for i in range(4):
            x = 55+i*307
            box(x,150,280,360,outline=COLORS[i])
            text(x+20,167,f'HEAD {i+1}   /   d_head = 8',21,COLORS[i],True)
            text(x+20,211,'Q       K       V',24)
            heat(x+45,264,7,7,27,seed=i*2,causal=True,phase=u)
            text(x+27,470,'past + self allowed',18,MUTED)
        text(61,532,'A = softmax(QK^T / sqrt(8) + causal mask)     |     head output = A V',25,TEAL)
        text(62,575,'Each 7 x 7 grid: query rows, key columns. Dark upper triangle = blocked future.',18,MUTED)
    elif scene == 5:
        stages = [('Multi-head','attention'), ('Add +','LayerNorm'), ('32 -> 64 -> 32','GELU network'), ('Add +','LayerNorm')]
        for i,(a,b) in enumerate(stages):
            x = 58+i*310
            box(x,265,260,150,outline=COLORS[i])
            text(x+20,293,a,25,COLORS[i],True)
            text(x+20,340,b,24)
            if i<3: arrow((x+267,340),(x+301,340),TEAL,phase)
        for a,b,y in [(78,485,212),(699,1108,465)]:
            line((a,340 if y==212 else 415),(a,y),MUTED)
            line((a,y),(b,y),MUTED)
            arrow((b,y),(b,258 if y==212 else 421),MUTED,phase)
            text(a+72,y-31 if y==212 else y+10,'residual / skip connection',19,MUTED)
        text(60,540,'1 ENCODER BLOCK     /     POST-NORM     /     TRAINING DROPOUT = 0.2',22,TEAL,True)
    elif scene == 6:
        xs = [120,450,780]
        counts = [32,64,32]
        positions = []
        for x,n in zip(xs,counts):
            positions.append([(x+(j//16)*27,215+(j%16)*18) for j in range(n)])
        for layer in range(2):
            for j,a in enumerate(positions[layer]):
                for k,b in enumerate(positions[layer+1]):
                    if (j*3+k)%13==0: line(a,b,'#254052',1)
        for layer,points in enumerate(positions):
            for j,(x,y) in enumerate(points):
                node(x,y,5,COLORS[(layer+int((math.sin(j+t*2)+1)*1.5))%4])
        for x,label,c in [(95,'32 INPUT',BLUE),(436,'64 HIDDEN',TEAL),(764,'32 OUTPUT',PURPLE)]: text(x,164,label,22,c,True)
        box(960,160,270,370)
        text(983,180,'GELU(x)',25,GOLD,True)
        line((982,416),(1208,416),MUTED,1)
        line((1085,255),(1085,461),MUTED,1)
        points=[]
        for j in range(180):
            v=-3+6*j/179
            g=.5*v*(1+math.erf(v/math.sqrt(2)))
            points.append((1085+v*36,416-g*48))
        d.line(points,fill=GOLD,width=4)
        text(980,487,'smooth nonlinearity',19,MUTED)
        text(61,548,'FFN(h) = W2 GELU(W1 h + b1) + b2',28,TEAL,True)
    elif scene == 7:
        heat(62,195,7,16,20,phase=u)
        text(62,370,'7 contextual token rows',21,MUTED)
        box(62,412,315,67,outline=PURPLE)
        text(82,429,'Read only the last CLS row',22,PURPLE,True)
        arrow((396,300),(484,300),PURPLE,phase)
        box(500,215,250,190,outline=TEAL)
        text(523,241,'Final LayerNorm',24,TEAL,True)
        text(523,296,'Linear: 32 -> 4',24)
        text(523,348,'class logits',21,MUTED)
        arrow((765,300),(842,300),TEAL,phase)
        probs=[.12,.68,.08,.12]
        for i,p in enumerate(probs):
            y=188+i*80
            text(873,y,f'Commander {chr(65+i)}',20,COLORS[i],True)
            box(873,y+32,255,17,'#1b2c45',radius=5)
            box(873,y+32,max(3,int(255*p*min(1,u*3))),17,COLORS[i],radius=5)
            text(1143,y+22,f'{p:.0%}',22)
        text(62,537,'Illustrative probabilities / four commander classes in the main experiment',23,MUTED)
    elif scene == 8:
        for x,label,detail,c in [(60,'PREDICTION','p(true class) = 0.68',TEAL),(488,'CROSS-ENTROPY','loss = -log(0.68) = 0.386',GOLD),(920,'ADAMW','update learned weights',PURPLE)]:
            box(x,229,307,173,outline=c)
            text(x+20,255,label,23,c,True)
            text(x+20,319,detail,20)
        arrow((383,310),(471,310),GOLD,phase)
        arrow((810,310),(903,310),PURPLE,phase)
        text(488,164,'Known training label: Commander B',23,GOLD)
        line((640,205),(640,225),GOLD,2)
        arrow((1070,455),(210,455),PURPLE,phase)
        text(378,478,'BACKPROPAGATION THROUGH THE NETWORK',22,PURPLE,True)
        text(61,540,'Training uses run-weighted cross-entropy. Prediction stops at the class scores.',23,TEAL)
    # Caption cards change on four-second beats; they remain readable at 720p.
    box(28,606,1224,76,'#182740',radius=12)
    text(48,627,CAPTIONS[scene][min(2,int(u*3))],21,WHITE)
    for i in range(9):
        x=44+i*134
        box(x,698,121,4,TEAL if i<scene else '#293952',radius=2)
        if i==scene: box(x,698,max(2,int(121*u)),4,TEAL,radius=2)
    return image


def verify_source(path):
    source=path.read_text(encoding='utf-8')
    tree=ast.parse(source)
    cls=next(n for n in tree.body if isinstance(n,ast.ClassDef) and n.name=='SmallTransformerClassifier')
    segment=ast.get_source_segment(source,cls)
    for token in ['self.d_model = 32','nhead=4','dim_feedforward=2 * self.d_model','dropout=0.2','activation="gelu"','num_layers=1','torch.triu','hidden[:, -1]']:
        assert token in segment, f'Architecture changed: {token}'
    assert 'nn.CrossEntropyLoss' in source and 'torch.optim.AdamW' in source
    assert abs(-math.log(.68)-.386)<.001
    return str(path)


if __name__=='__main__':
    source=Path('C:/dev/neural-network-practice/neural_network_practice_codex.py')
    if not source.exists(): source=ROOT/'experiments/neural-network-practice/neural_network_practice_codex.py'
    checked=verify_source(source)
    FRAMES.mkdir(parents=True,exist_ok=True)
    previews=[]
    for scene in range(9):
        im=render((scene*12+9)*FPS)
        im.save(OUT/f'scene-{scene+1:02}.png')
        previews.append(im.resize((640,360)))
    sheet=Image.new('RGB',(1920,1080),BG)
    for i,im in enumerate(previews): sheet.paste(im,((i%3)*640,(i//3)*360))
    sheet.save(OUT/'storyboard.jpg',quality=92)
    if '--preview' in sys.argv:
        print('Architecture assertions passed; storyboard rendered.',flush=True)
        sys.exit()
    for i in range(FPS*SECONDS):
        render(i).save(FRAMES/f'{i:05}.png',compress_level=1)
        if i%(FPS*12)==0: print(f'Rendered scene {i//(FPS*12)+1}/9',flush=True)
    (OUT/'manifest.json').write_text(json.dumps({'source':checked,'fps':FPS,'frames':FPS*SECONDS,'duration_seconds':SECONDS,'resolution':[W,H],'illustrative_values':True,'captions':CAPTIONS},indent=2))
    print('All frames rendered.',flush=True)
