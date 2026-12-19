#!/usr/bin/env python3
"""Korg Remote - builds the manual in the five languages.

  docs/manuale/src/<lang>.md   the text of each language
  docs/manuale/src/code.txt    commands and files, the same for everybody
  -> docs/manuale/korg-remote-<lang>.md and .html

In the sources:
  [[testo italiano]]   a text of the programs (button, tab, message): replaced
                       by the one the program shows in that language, taken from
                       common/KorgRemoteCommon/src/KRLangData.inc
  @@name               the block "name" of code.txt
  {{version}}          the version of the programs

The build stops when a text is not in the program, or when a language has not
the same sections, program texts, code blocks, links and tables as Italian.
Needs python3-markdown.
"""
import base64
import collections
import html
import os
import re
import sys

import markdown

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LANGS = [('it', 'Italiano', 'Indice'), ('en', 'English', 'Contents'), ('fr', 'Français', 'Sommaire'),
         ('es', 'Español', 'Índice'), ('zh', '简体中文', '目录')]
HTML_LANG = {'zh': 'zh-Hans'}


def read(*path):
    with open(os.path.join(*path), encoding='utf-8') as f:
        return f.read()


def load_texts():
    """{italian text: {lang: text}}"""
    src = read(ROOT, 'common', 'KorgRemoteCommon', 'src', 'KRLangData.inc')
    lit = r"((?:'(?:[^']|'')*'|\s|\+)+)"
    entry = re.compile(r"\(K: %s;\s*En: %s;\s*Fr: %s;\s*Es: %s;\s*Zh: %s\)" % ((lit,) * 5))

    def plain(s):
        return ''.join(p.replace("''", "'") for p in re.findall(r"'((?:[^']|'')*)'", s))
    res = {}
    for m in entry.finditer(src):
        it, en, fr, es, zh = map(plain, m.groups())
        res[it] = {'it': it, 'en': en, 'fr': fr, 'es': es, 'zh': zh}
    return res


def load_code():
    res = {}
    for part in re.split(r'^=== ', read(HERE, 'src', 'code.txt'), flags=re.M)[1:]:
        head, body = part.split('\n', 1)
        name, kind = head.split()
        res[name] = '```%s\n%s\n```' % (kind, body.strip('\n'))
    return res


TEXTS = load_texts()
CODE = load_code()
VERSION = re.search(r"KR_PRODUCT_VERSION = '([^']+)'",
                    read(ROOT, 'common', 'KorgRemoteCommon', 'src', 'KRTypes.pas')).group(1)


def label(key, lang):
    for k in (key, key + '...', key + ':', key + ': ', key + ' ', ' ' + key):
        if k in TEXTS:
            return re.sub(r'\s*(\.\.\.|[:：])?\s*$', '', TEXTS[k][lang]).strip()
    raise SystemExit('%s.md: "%s" is not a text of the programs' % (lang, key))


def shape(src):
    """What must be the same in every language."""
    return {
        'sections': re.findall(r'^(#+ [\d.]+)', src, flags=re.M),
        'program texts': collections.Counter(re.findall(r'\[\[(.+?)\]\]', src)),
        'code blocks': re.findall(r'^@@(\S+)', src, flags=re.M),
        'code words': collections.Counter(re.findall(r'`([^`\n]+)`', src)),
        'table rows': len(re.findall(r'^\|', src, flags=re.M)),
        'references': collections.Counter(re.findall(r'§[\d.]*\d', src)),
        'numbered steps': len(re.findall(r'^\d+\. ', src, flags=re.M)),
        'bullets': len(re.findall(r'^\* ', src, flags=re.M)),
    }


def compare(lang, ref, cur):
    ok = True
    for k in ref:
        if ref[k] == cur[k]:
            continue
        ok = False
        if isinstance(ref[k], collections.Counter):
            print('%s: %s: missing %s, extra %s' % (lang, k, dict(ref[k] - cur[k]), dict(cur[k] - ref[k])))
        else:
            print('%s: %s differ:\n  it %s\n  %s %s' % (lang, k, ref[k], lang, cur[k]))
    return ok


def to_markdown(src, lang):
    src = src.replace('{{version}}', VERSION)
    src = re.sub(r'^@@(\S+)', lambda m: CODE[m.group(1)], src, flags=re.M)
    return re.sub(r'\[\[(.+?)\]\]', lambda m: '**%s**' % label(m.group(1), lang).replace('|', '\\|'), src)


CSS = """
:root{--fg:#1c2733;--dim:#5b6875;--bg:#fff;--soft:#f4f6f8;--line:#d9dfe5;--accent:#9a6b00}
@media(prefers-color-scheme:dark){:root{--fg:#e3e8ed;--dim:#9aa7b3;--bg:#14191f;--soft:#1e252d;--line:#333d47;--accent:#e0b040}}
*{box-sizing:border-box}
body{margin:0;color:var(--fg);background:var(--bg);font:16px/1.6 system-ui,"Segoe UI","Noto Sans","Noto Sans CJK SC","Microsoft YaHei",sans-serif}
a{color:var(--accent)}
nav{position:fixed;inset:0 auto 0 0;width:300px;overflow:auto;padding:20px;background:var(--soft);border-right:1px solid var(--line);font-size:14px}
nav img{width:64px;display:block}
nav ul{list-style:none;margin:0;padding:0}nav ul ul{padding-left:14px}
nav li{margin:5px 0}nav a{text-decoration:none;color:var(--fg)}nav a:hover{color:var(--accent)}
.langs{margin:12px 0 18px;line-height:2}.langs a,.langs b{margin-right:10px}
main{margin-left:300px;padding:28px 44px 80px;max-width:1080px}
h1{line-height:1.2}h2{margin-top:2.2em;padding-top:.6em;border-top:1px solid var(--line)}h3{margin-top:1.8em}
table{border-collapse:collapse;display:block;overflow-x:auto;margin:1em 0;font-size:15px}
th,td{border:1px solid var(--line);padding:6px 10px;text-align:left;vertical-align:top}th{background:var(--soft)}
code{background:var(--soft);padding:1px 4px;border-radius:3px;font:14px/1.5 ui-monospace,Consolas,"DejaVu Sans Mono",monospace;overflow-wrap:break-word}
pre{background:var(--soft);border:1px solid var(--line);border-radius:4px;padding:12px;white-space:pre-wrap}pre code{padding:0;overflow-wrap:normal}
blockquote{margin:1em 0;padding:2px 16px;border-left:4px solid var(--accent);background:var(--soft)}
@media(max-width:900px){nav{position:static;width:auto;border-right:0;border-bottom:1px solid var(--line)}main{margin:0;padding:16px}}
@media print{:root{--fg:#000;--bg:#fff;--soft:#f4f6f8;--line:#bbb}nav{display:none}main{margin:0;padding:0;max-width:none}body{font-size:11pt}
table{display:table}h2,h3{break-after:avoid}tr,pre,blockquote{break-inside:avoid}}
"""


def slug(value, separator):
    """'4.2 Title' -> 's4-2': the same address in every language"""
    m = re.match(r'([\d.]+)', value)
    return 's' + m.group(1).strip('.').replace('.', '-') if m else 'top'


def to_html(md, lang, contents, logo):
    conv = markdown.Markdown(extensions=['tables', 'fenced_code', 'toc', 'sane_lists'],
                             extension_configs={'toc': {'slugify': slug, 'toc_depth': '2-3'}})
    body = conv.convert(md)
    body = re.sub(r'§(\d+(?:\.\d+)?)',
                  lambda m: '<a href="#s%s">§%s</a>' % (m.group(1).replace('.', '-'), m.group(1)), body)
    title = re.search(r'^# (.+)$', md, flags=re.M).group(1)
    langs = ' '.join('<b>%s</b>' % n if c == lang else
                     '<a href="korg-remote-%s.html" lang="%s" hreflang="%s">%s</a>' % (c, *[HTML_LANG.get(c, c)] * 2, n)
                     for c, n, _ in LANGS)
    return ('<!DOCTYPE html>\n<html lang="%s">\n<head>\n<meta charset="utf-8">\n'
            '<meta name="viewport" content="width=device-width,initial-scale=1">\n<title>%s</title>\n'
            '<style>%s</style>\n</head>\n<body>\n<nav><img alt="Korg Remote" src="data:image/png;base64,%s">\n'
            '<div class="langs">%s</div>\n<b>%s</b>\n%s</nav>\n<main>\n%s\n</main>\n</body>\n</html>\n'
            % (HTML_LANG.get(lang, lang), html.escape(title), CSS, logo, langs, contents, conv.toc, body))


def main():
    src = {c: read(HERE, 'src', c + '.md') for c, _, _ in LANGS
           if len(sys.argv) < 2 or c in sys.argv[1:]}
    ref = shape(read(HERE, 'src', 'it.md'))
    out = {c: to_markdown(s, c) for c, s in src.items()}
    if not all([compare(c, ref, shape(s)) for c, s in src.items()]):
        sys.exit(1)
    with open(os.path.join(ROOT, 'branding', 'png', 'korgremote-128.png'), 'rb') as f:
        logo = base64.b64encode(f.read()).decode()
    for c, _, contents in LANGS:
        if c not in out:
            continue
        base = os.path.join(HERE, 'korg-remote-' + c)
        with open(base + '.md', 'w', encoding='utf-8') as f:
            f.write('<!-- generated by make-manual.py from src/%s.md: do not edit -->\n\n' % c + out[c])
        with open(base + '.html', 'w', encoding='utf-8') as f:
            f.write(to_html(out[c], c, contents, logo))
        print('korg-remote-%s: %d sections, %d program texts' %
              (c, len(ref['sections']), sum(ref['program texts'].values())))


if __name__ == '__main__':
    main()
