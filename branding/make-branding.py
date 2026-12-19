#!/usr/bin/env python3
"""Korg Remote - genera icone e logo incorporato da logo-originale.png.

    python3 branding/make-branding.py

Produce (rigenerare dopo ogni modifica del logo):
  branding/korgremote-trasparente.png   logo 1024 px con sfondo trasparente
  branding/png/korgremote-<N>.png       16..512 px (icone Linux, hicolor)
  branding/korgremote.ico               icona Windows (16..256 px)
  <progetto>/<Progetto>.ico             icona di ogni programma grafico (.lpi)
  remote/KorgRemoteUI/KRUILogo.inc      logo PNG 256 px incorporato (KRUILogo.pas)
Richiede Python 3 con Pillow. Voci .ico in formato BMP: LCL 3.0 non legge
le voci PNG ("Bitmap with unknown compression").
"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = os.path.join(HERE, 'logo-originale.png')

def transparent(img):
    """Sfondo nero -> trasparente: riempimento dai bordi delle zone quasi nere."""
    img = img.convert('RGB')
    w, h = img.size
    dark = img.convert('L').point(lambda v: 255 if v < 28 else 0)
    # riempie (valore 128) solo il nero collegato ai bordi
    for seed in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]:
        if dark.getpixel(seed) == 255:
            ImageDraw.floodfill(dark, seed, 128)
    bg = dark.point(lambda v: 255 if v == 128 else 0)
    # l'interno dell'emblema circolare resta opaco (le zone scure tra gli
    # anelli comunicano con l'esterno attraverso le fessure)
    r = int(min(w, h) * 0.40)
    ImageDraw.Draw(bg).ellipse((w // 2 - r, h // 2 - r, w // 2 + r, h // 2 + r), fill=0)
    bg = bg.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(1.5))
    alpha = bg.point(lambda v: 255 - v)
    out = img.convert('RGBA')
    out.putalpha(alpha)
    return out.crop(out.getbbox())

def square(img, size, margin=0.0):
    w, h = img.size
    side = int(max(w, h) * (1 + 2 * margin))
    canvas = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    canvas.paste(img, ((side - w) // 2, (side - h) // 2), img)
    return canvas.resize((size, size), Image.LANCZOS)

def main():
    logo = transparent(Image.open(SRC))
    big = square(logo, 1024, 0.01)
    big.save(os.path.join(HERE, 'korgremote-trasparente.png'), optimize=True)
    os.makedirs(os.path.join(HERE, 'png'), exist_ok=True)
    for n in (16, 22, 24, 32, 48, 64, 128, 256, 512):
        big.resize((n, n), Image.LANCZOS).save(os.path.join(HERE, 'png', 'korgremote-%d.png' % n), optimize=True)
    sizes = [(n, n) for n in (16, 24, 32, 48, 64, 128, 256)]
    ico = os.path.join(HERE, 'korgremote.ico')
    big.save(ico, format='ICO', sizes=sizes, bitmap_format='bmp')
    for d, name in (('remote/KorgRemote', 'KorgRemote'),
                    ('remote/KorgRemoteAdmin', 'KorgRemoteAdmin'),
                    ('server/KorgRemoteServerConfig', 'KorgRemoteServerConfig')):
        big.save(os.path.join(ROOT, d, name + '.ico'), format='ICO', sizes=sizes, bitmap_format='bmp')
    # logo incorporato nei programmi (schermata di avvio, Informazioni)
    tmp = os.path.join(HERE, 'png', 'korgremote-256.png')
    data = open(tmp, 'rb').read()
    lines = ['{ Generato da branding/make-branding.py: non modificare a mano. }',
             'const',
             '  KR_LOGO_PNG_SIZE = %d;' % len(data),
             '  KR_LOGO_PNG: array[0..%d] of Byte = (' % (len(data) - 1)]
    for i in range(0, len(data), 20):
        chunk = ','.join('$%02X' % b for b in data[i:i + 20])
        lines.append('    ' + chunk + (',' if i + 20 < len(data) else ');'))
    open(os.path.join(ROOT, 'remote/KorgRemoteUI/KRUILogo.inc'), 'w').write('\n'.join(lines) + '\n')
    print('ok: %d byte di logo incorporato' % len(data))

if __name__ == '__main__':
    main()
