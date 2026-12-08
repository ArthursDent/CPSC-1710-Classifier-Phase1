"""Compose the actual-model renders into two transparent, labeled single rows."""
import json
import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT/'outputs/roster-images'
CELL_W, CELL_H = 400, 450
FONT = ImageFont.truetype('C:/Windows/Fonts/segoeuib.ttf', 29)


def wrap(name):
    lines, current = [], ''
    for word in name.split():
        candidate = f'{current} {word}'.strip()
        if FONT.getlength(candidate) > CELL_W-30 and current:
            lines.append(current)
            current = word
        else:
            current = candidate
    lines.append(current)
    assert len(lines) <= 3, name
    return lines


def main():
    manifest = json.loads((OUT/'manifest.json').read_text())
    checks = {}
    for group in ('units', 'buildings'):
        items = manifest[group]
        strip = Image.new('RGBA', (len(items)*CELL_W, CELL_H))
        cells = []
        for idx, item in enumerate(items):
            image = Image.open(OUT/item['file']).convert('RGBA')
            alpha = image.getchannel('A')
            assert alpha.getextrema() == (0, 255), item['id']
            bounds = alpha.getbbox()
            assert bounds and bounds[2]-bounds[0] > 20 and bounds[3]-bounds[1] > 20, item['id']
            assert min(bounds[0], bounds[1], image.width-bounds[2], image.height-bounds[3]) > 3, f'Clipped: {item["id"]}'
            image = image.crop(bounds)
            image.thumbnail((CELL_W-30, 322), Image.Resampling.LANCZOS)
            cell = Image.new('RGBA', (CELL_W, CELL_H))
            cell.alpha_composite(image, ((CELL_W-image.width)//2, 332-image.height))
            draw = ImageDraw.Draw(cell)
            for line, value in enumerate(wrap(item['name'])):
                draw.text((CELL_W//2, 353+line*33), value, font=FONT, anchor='mt',
                          fill='#172a43', stroke_width=2, stroke_fill='#ffffff')
            strip.alpha_composite(cell, (idx*CELL_W, 0))
            cells.append(cell)
        destination = OUT/f'{group}-row.png'
        strip.save(destination, optimize=True)
        # Review-only contact sheet, preserving the final single-row files.
        cols = 6
        sheet = Image.new('RGB', (cols*240, math.ceil(len(cells)/cols)*270), '#f1f4f7')
        for idx, cell in enumerate(cells):
            thumbnail = cell.resize((240, 270), Image.Resampling.LANCZOS)
            sheet.paste(thumbnail, ((idx%cols)*240, (idx//cols)*270), thumbnail)
        sheet.save(OUT/f'{group}-review.jpg', quality=94)
        checks[group] = {'count':len(items), 'size':strip.size, 'alpha':'transparent', 'file':str(destination)}
    (OUT/'verification.json').write_text(json.dumps(checks, indent=2))
    print(json.dumps(checks, indent=2))


if __name__ == '__main__':
    main()
