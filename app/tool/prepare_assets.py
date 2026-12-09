"""Copy and prepare the app assets from the inputs folder.

Usage (from app/):  python tool/prepare_assets.py <inputs_dir>
<inputs_dir> holds art/ and sounds/ as prepared for the app. Texts are
turned into Dart data separately (no process notes in this repository).
Writes into app/assets/. Safe to run again; it overwrites the outputs.
"""
import shutil
import sys
from pathlib import Path

from PIL import Image

SRC = Path(sys.argv[1])
OUT = Path(__file__).resolve().parents[1] / 'assets'

POSES = ['codefather_calm', 'codefather_answer', 'codefather_announce',
         'narrator_gatekeeper', 'logo']
BACKGROUNDS = ['village_top', 'village_top_day', 'gate']  # kept at source size
SHEETS = ['portraits_sheet', 'portraits_sheet_2', 'portraits_sheet_3',
          'portraits_sheet_4']  # 5 x 3 grid each, p01..p60 in reading order
SOUNDS = ['village_ambience.ogg', 'rooster.mp3', 'knife_01.mp3', 'knife_02.mp3',
          'gate_close.mp3', 'gotcha_sting.mp3', 'vote_reveal.mp3',
          'night_fall.mp3', 'night_fall_crickets.ogg']


def poses():
    d = OUT / 'images'
    d.mkdir(parents=True, exist_ok=True)
    for name in POSES:
        im = Image.open(SRC / 'art' / f'{name}.png').convert('RGBA')
        im.resize((1024, 1024), Image.LANCZOS).save(d / f'{name}.png', optimize=True)
    # Android launcher icon: the logo on a dark square with safe margins.
    logo = Image.open(SRC / 'art' / 'logo.png').convert('RGBA')
    icon = Image.new('RGBA', (1024, 1024), (14, 10, 10, 255))
    inner = logo.resize((760, 760), Image.LANCZOS)
    icon.alpha_composite(inner, (132, 132))
    icon.save(d / 'app_icon.png', optimize=True)


def backgrounds():
    d = OUT / 'images'
    for name in BACKGROUNDS:
        im = Image.open(SRC / 'art' / f'{name}.png').convert('RGB')
        im.save(d / f'{name}.jpg', quality=90, optimize=True)


def portraits(size=384):
    d = OUT / 'portraits'
    d.mkdir(parents=True, exist_ok=True)
    n = 0
    for sheet in SHEETS:
        im = Image.open(SRC / 'art' / f'{sheet}.png').convert('RGBA')
        w, h = im.size
        for row in range(3):
            for col in range(5):
                n += 1
                cell = im.crop((col * w // 5, row * h // 3,
                                (col + 1) * w // 5, (row + 1) * h // 3))
                alpha = cell.getchannel('A').point(lambda a: 255 if a > 32 else 0)
                box = alpha.getbbox()
                if box:
                    cell = cell.crop(box)
                side = max(cell.size)
                square = Image.new('RGBA', (side, side), (0, 0, 0, 0))
                square.alpha_composite(cell, ((side - cell.width) // 2,
                                              (side - cell.height) // 2))
                square.resize((size, size), Image.LANCZOS).save(
                    d / f'p{n:02d}.png', optimize=True)
    return n


def sounds():
    d = OUT / 'sounds'
    d.mkdir(parents=True, exist_ok=True)
    for name in SOUNDS:
        shutil.copy2(SRC / 'sounds' / name, d / name)
    for folder in ['narrator', 'judge']:
        target = d / folder
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(SRC / 'sounds' / folder, target)


if __name__ == '__main__':
    poses()
    backgrounds()
    print('portraits:', portraits())
    sounds()
    print('done ->', OUT)
