#!/usr/bin/env python3
"""Điền dạng chia 5 thì (présent, futur proche, passé composé, imparfait, futur simple) cho các động từ
trong scripts/taxi2/src/*.json còn thiếu, theo định dạng verbs.json của french-a1.

Cần thư viện chia động từ verbecc (pip install verbecc), chỉ dùng khi soạn nội dung, app không cần.
Động từ phản thân viết dạng "se souvenir" / "s'inquiéter". Sau khi điền, người soạn vẫn đọc lại.
Chạy: python3 scripts/taxi2/chia.py
"""
import glob, json, os, re, logging

logging.disable(logging.CRITICAL)
from verbecc import CompleteConjugator  # noqa: E402

ROOT = os.path.dirname(os.path.abspath(__file__))
C = CompleteConjugator(lang='fr')
PERS = [('je', '1', 's'), ('tu', '2', 's'), ('il', '3', 's'), ('nous', '1', 'p'), ('vous', '2', 'p'), ('ils', '3', 'p')]
ALLER = {'je': 'vais', 'tu': 'vas', 'il': 'va', 'nous': 'allons', 'vous': 'allez', 'ils': 'vont'}
REFL = {'je': 'me', 'tu': 'te', 'il': 'se', 'nous': 'nous', 'vous': 'vous', 'ils': 'se'}
VOWEL = re.compile(r"^[aeiouyhâàäéèêëîïôöûùüœ]", re.I)


def strip_subject(form, p):
    form = form.strip()
    for pre in (["j'", 'je '] if p == 'je' else [p + ' ', 'il ' if p == 'il' else p + ' ']):
        if form.lower().startswith(pre):
            return form[len(pre):]
    return form


def pick(rows, p, num, gender='m'):
    cand = [r for r in rows if r.get('p') == p and r.get('n') == num]
    for r in cand:
        if r.get('g', 'm') == gender and r.get('pr') not in ('on', 'elle', 'elles'):
            return r['c'][0]
    return cand[0]['c'][0]


def conj(inf):
    refl = inf.startswith('se ') or inf.startswith("s'")
    base = inf[3:] if inf.startswith('se ') else inf[2:] if inf.startswith("s'") else inf
    r = json.loads(str(C.conjugate(inf if refl else base)))
    ind = r['moods']['indicatif']
    out = {}
    names = {'present': 'présent', 'passe_compose': 'passé-composé', 'imparfait': 'imparfait', 'futur_simple': 'futur-simple'}
    for key, mood in names.items():
        out[key] = {}
        for pers, p, n in PERS:
            out[key][pers] = strip_subject(pick(ind[mood], p, n), pers)
    out['futur_proche'] = {}
    for pers, p, n in PERS:
        if refl:
            r_ = REFL[pers]
            inf_part = (r_[0] + "'" + base) if VOWEL.match(base) and r_ in ('me', 'te', 'se') else r_ + ' ' + base
        else:
            inf_part = base
        out['futur_proche'][pers] = ALLER[pers] + ' ' + inf_part
    pc = out['passe_compose']['il'].split(' ')
    pp = pc[-1]
    aux = 'etre' if refl or 'est' in pc else 'avoir'
    return out, pp, aux, base


for path in sorted(glob.glob(os.path.join(ROOT, 'src', 'l*.json'))):
    with open(path, encoding='utf-8') as f:
        d = json.load(f)
    changed = False
    for v in d.get('verbs', []):
        if v.get('tenses') and all(v['tenses'].get(t) for t in ['present', 'futur_proche', 'passe_compose', 'imparfait', 'futur_simple']):
            continue
        tenses, pp, aux, base = conj(v['inf'])
        v['tenses'] = tenses
        v.setdefault('pp', pp)
        v.setdefault('aux', aux)
        if v['inf'] != base:
            v.setdefault('reflexive', True)
            v.setdefault('sort', base)
        changed = True
        print(os.path.basename(path), v['inf'], tenses['present']['je'], tenses['passe_compose']['nous'], tenses['futur_simple']['ils'])
    if changed:
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(d, f, ensure_ascii=False, indent=1)
