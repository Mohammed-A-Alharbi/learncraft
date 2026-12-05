"""Bundles the Lucide icon set (ISC licence) as LearnCraft's space icons.

    npm pack lucide-static        # or download the tarball from npm
    tar -xzf lucide-static-*.tgz
    python tool/icons/build_space_icons.py path/to/package

Writes:
  assets/fonts/Lucide.ttf              the icon font (drawn as text, so
                                       Flutter's icon tree shaking leaves it whole)
  assets/fonts/Lucide-LICENSE.txt      its licence
  assets/icons/space_icons.json        [[name, codepoint, "tag tag …"], …]
                                       for search in the icon picker

One entry per drawing: names that are aliases of the same glyph (Lucide
keeps old names working) fold into the first, and add their words to its
search words. Needs fontTools.
"""

import hashlib
import json
import shutil
import sys
from pathlib import Path

from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]


def main(package: Path) -> None:
    codepoints = json.loads((package / 'font' / 'codepoints.json').read_text(encoding='utf8'))
    tags = json.loads((package / 'tags.json').read_text(encoding='utf8'))
    version = json.loads((package / 'package.json').read_text(encoding='utf8'))['version']

    font = TTFont(package / 'font' / 'lucide.ttf')
    cmap, glyf = font.getBestCmap(), font['glyf']

    # Group names by the drawing they show; the first name leads.
    groups: dict[str, list[str]] = {}
    for name, code in codepoints.items():
        if code not in cmap:
            continue  # brand logos are listed but not drawn
        key = hashlib.md5(glyf[cmap[code]].compile(glyf)).hexdigest()
        groups.setdefault(key, []).append(name)

    catalog = []
    for names in groups.values():
        lead = next((n for n in names if n in tags), names[0])
        words = []
        for n in [lead, *names]:
            for t in [*tags.get(n, []), *(n.split('-') if n != lead else [])]:
                t = t.strip().lower()
                if t and t not in words and t not in lead.split('-'):
                    words.append(t)
        catalog.append([lead, codepoints[lead], ' '.join(words)])
    catalog.sort(key=lambda e: e[0])

    out = ROOT / 'assets' / 'icons' / 'space_icons.json'
    out.write_text(json.dumps({'source': f'lucide-static {version}', 'icons': catalog}, ensure_ascii=False, separators=(',', ':')), encoding='utf8')
    shutil.copyfile(package / 'font' / 'lucide.ttf', ROOT / 'assets' / 'fonts' / 'Lucide.ttf')
    shutil.copyfile(package / 'LICENSE', ROOT / 'assets' / 'fonts' / 'Lucide-LICENSE.txt')
    print(f'{len(catalog)} icons from lucide-static {version} -> {out.relative_to(ROOT)}')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]))
