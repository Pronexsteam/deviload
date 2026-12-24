"""The iPhone app's translations (mobile/ios/DevilMusic/*.lproj) plus Android's own (tools/strings-android.json) as assets/l10n-<language>.json.

usage: python tools/strings.py     Fails when a text used in the Kotlin sources has no Russian or Spanish.
"""
import json, pathlib, re, sys
here = pathlib.Path(__file__).resolve().parent.parent
ios = here.parent / 'ios' / 'DevilMusic'
own = json.loads((here / 'tools' / 'strings-android.json').read_text(encoding='utf-8'))
entry = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;', re.M)
plain = lambda s: json.loads('"' + re.sub(r'\\U([0-9a-fA-F]{4})', r'\\u\1', s) + '"')
used = set()
for file in (here / 'app/src/main/java').rglob('*.kt'):
    if file.name == 'devil_music_core.kt': continue
    used |= {json.loads('"' + m.replace('\\$', '$') + '"') for m in re.findall(r'\bt\(\s*"((?:[^"\\]|\\.)*)"', file.read_text(encoding='utf-8'))}
bad = []
for index, language in enumerate(('ru', 'es')):
    words = {plain(k): plain(v) for k, v in entry.findall((ios / f'{language}.lproj' / 'Localizable.strings').read_text(encoding='utf-8'))}
    words.update({k: v[index] for k, v in own.items()})
    bad += [f'{language}: {k}' for k in sorted(used) if k not in words]
    out = {k: re.sub(r'%(?:\d\$)?(?:lld|ld|d|@)', '%s', v) for k, v in words.items() if k in used}
    (here / 'app/src/main/assets' / f'l10n-{language}.json').write_text(json.dumps(out, ensure_ascii=False, indent=0, sort_keys=True), encoding='utf-8', newline='\n')
print(len(used), 'texts'); [print('missing', b) for b in bad]; sys.exit(1 if bad else 0)
