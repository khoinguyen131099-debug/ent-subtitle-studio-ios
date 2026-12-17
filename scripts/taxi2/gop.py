#!/usr/bin/env python3
"""Gộp nội dung Taxi 2! (scripts/taxi2/src/lNN.json) thành các gói a2 trong Taxi2/content/a2/ và kiểm tra.

Mỗi tệp nguồn: {"lesson": {...}, "grammar": [...], "exercises": [...], "vocab": [...], "verbs": [...]}.
- Động từ trong nguồn chỉ cần inf, vi, examples (5 thì); các dạng chia do scripts/taxi2/chia.py điền sẵn.
- Từ hoặc động từ đã có trong Taxi 1! (FrenchA1/content/a1) thì bỏ, không tạo bản thứ hai.
- Kiểm tra theo luật của french-a1 (tests/lessons.test.js) và docs/lecon-prompt.md.
Chạy: python3 scripts/taxi2/gop.py
"""
import json, glob, os, re, sys, unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
A1 = os.path.join(ROOT, 'FrenchA1', 'content')
OUT = os.path.join(ROOT, 'Taxi2', 'content')
AUDIO = os.path.join(ROOT, 'Taxi2', 'audio')
TENSES = ['present', 'futur_proche', 'passe_compose', 'imparfait', 'futur_simple']
PERSONS = ['je', 'tu', 'il', 'nous', 'vous', 'ils']
errors, notes = [], []


def items(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)['items']


def key_fr(s):
    s = unicodedata.normalize('NFC', str(s)).lower().replace('’', "'").strip()
    return re.sub(r'\s+', ' ', s)


def norm(s):
    s = unicodedata.normalize('NFC', str(s or '')).lower()
    s = re.sub(r"[‘’ʼ`´]", "'", s)
    s = re.sub(r'\s+', ' ', s).strip()
    s = re.sub(r'\s+([?!:;,.])', r'\1', s)
    return re.sub(r'[.!?…]+$', '', s).strip()


a1 = {k: items(os.path.join(A1, 'a1', k + '.json')) for k in ['lessons', 'grammar', 'exercises', 'vocab', 'verbs']}
a1_ids = {it['id'] for k in a1 for it in a1[k]}
a1_vocab = {(key_fr(v.get('article', '')), key_fr(v['fr'])) for v in a1['vocab']}
a1_vocab_fr = {key_fr(v['fr']) for v in a1['vocab']}
a1_verbs = {key_fr(v['inf']) for v in a1['verbs']}
a1_grammar = {g['id'] for g in a1['grammar']}

out = {k: [] for k in ['lessons', 'grammar', 'exercises', 'vocab', 'verbs']}
seen = set()
srcs = sorted(glob.glob(os.path.join(ROOT, 'scripts', 'taxi2', 'src', 'l*.json')))
for path in srcs:
    name = os.path.basename(path)
    with open(path, encoding='utf-8') as f:
        d = json.load(f)
    out['lessons'].append(d['lesson'])
    out['grammar'] += d.get('grammar', [])
    out['exercises'] += d.get('exercises', [])
    for v in d.get('vocab', []):
        if key_fr(v['fr']) in a1_vocab_fr:
            notes.append(f'{name}: từ "{v["fr"]}" đã có ở Taxi 1!, dùng lại')
            continue
        out['vocab'].append(v)
    for v in d.get('verbs', []):
        if key_fr(v['inf']) in a1_verbs:
            notes.append(f'{name}: động từ "{v["inf"]}" đã có ở Taxi 1!, dùng lại')
            continue
        out['verbs'].append(v)

# Bỏ trùng trong chính Taxi 2! (từ học ở Leçon trước giữ bản đầu tiên).
for kind, keyf in [('vocab', lambda v: key_fr(v['fr'])), ('verbs', lambda v: key_fr(v['inf']))]:
    keep, have = [], set()
    for v in out[kind]:
        k = keyf(v)
        if k in have:
            continue
        have.add(k)
        keep.append(v)
    out[kind] = keep

for kind in out:
    for it in out[kind]:
        i = it.get('id')
        if not i or not i.startswith('a2.'):
            errors.append(f'{kind}: mã phải bắt đầu bằng a2.: {i}')
        if i in seen or i in a1_ids:
            errors.append(f'{kind}: mã trùng {i}')
        seen.add(i)

grammar_ids = a1_grammar | {g['id'] for g in out['grammar']}
all_ex = a1['exercises'] + out['exercises']
for g in out['grammar']:
    for k in ['title_vi', 'title_fr', 'sections']:
        if not g.get(k):
            errors.append(f'{g["id"]}: thiếu {k}')
    g.setdefault('practice', 'verb')
    own = [e for e in out['exercises'] if e.get('grammar') == g['id']]
    if sum(1 for e in own if e.get('demo')) < 2 or sum(1 for e in own if not e.get('demo')) < 8:
        errors.append(f'{g["id"]}: cần ≥2 ví dụ mẫu và ≥8 bài tập (đang có {len(own)})')
for e in out['exercises']:
    for k in ['topic', 'prompt_vi', 'answers', 'explain']:
        if not e.get(k):
            errors.append(f'{e["id"]}: thiếu {k}')
    if e.get('grammar') and e['grammar'] not in grammar_ids:
        errors.append(f'{e["id"]}: chủ đề {e["grammar"]} không có')
    ans = {norm(a) for a in e.get('answers', [])}
    for w in (e.get('wrong') or {}):
        if norm(w) in ans:
            errors.append(f'{e["id"]}: lỗi "{w}" lại nằm trong đáp án')
        if (e['wrong'][w] or {}).get('kind') not in ('grammar', 'conjugation', 'spelling', 'accent'):
            errors.append(f'{e["id"]}: kind của lỗi "{w}" không hợp lệ')

def audio_ok(p, where):
    if p and not os.path.isfile(os.path.join(AUDIO, p)):
        errors.append(f'{where}: thiếu audio {p}')

for l in out['lessons']:
    lid = l['id']
    for k in ['title_vi', 'title_fr', 'summary', 'goals', 'steps']:
        if not l.get(k):
            errors.append(f'{lid}: thiếu {k}')
    ids = set()
    for s in l['steps']:
        w = f'{lid}/{s.get("id")}'
        if s.get('id') in ids:
            errors.append(f'{w}: trùng mã bước')
        ids.add(s.get('id'))
        if not s.get('title'):
            errors.append(f'{w}: thiếu title')
        if not any(s.get(k) for k in ['say', 'words', 'lines', 'examples', 'table', 'checklist']):
            errors.append(f'{w}: không có nội dung')
        if s.get('grammar') and s['grammar'] not in grammar_ids:
            errors.append(f'{w}: chủ đề {s["grammar"]} không có')
        p = s.get('practice')
        if p:
            if p.get('grammar') and p['grammar'] not in grammar_ids:
                errors.append(f'{w}: chủ đề luyện tập {p["grammar"]} không có')
            pool = [e for e in all_ex if (p.get('grammar') and e.get('grammar') == p['grammar']) or
                    (p.get('lesson') and e.get('lesson') == p['lesson'] and (not p.get('set') or e.get('set') == p['set']))]
            if not [e for e in pool if not e.get('demo')]:
                errors.append(f'{w}: bước luyện tập không có bài nào')
        for x in s.get('words', []):
            if not x.get('fr') or not x.get('vi'):
                errors.append(f'{w}: từ thiếu fr/vi {x}')
            audio_ok(x.get('audio'), w)
        for x in s.get('lines', []):
            if not x.get('who') or not x.get('fr') or not x.get('vi'):
                errors.append(f'{w}: câu thoại thiếu who/fr/vi {x}')
            audio_ok(x.get('audio'), w)
        for x in s.get('examples', []):
            if not x.get('fr') or not x.get('vi'):
                errors.append(f'{w}: ví dụ thiếu fr/vi {x}')
            audio_ok(x.get('audio'), w)
        for a in s.get('audios', []):
            audio_ok(a.get('audio'), w)
        t = s.get('table')
        if t and any(len(r) != len(t['head']) for r in t['rows']):
            errors.append(f'{w}: bảng lệch số cột')

for v in out['verbs']:
    for t in TENSES:
        for p in PERSONS:
            if not ((v.get('tenses') or {}).get(t) or {}).get(p):
                errors.append(f'{v["id"]}: thiếu {t}/{p} (chạy scripts/taxi2/chia.py)')
        if not (v.get('examples') or {}).get(t):
            errors.append(f'{v["id"]}: thiếu ví dụ {t}')
    for k in ['aux', 'pp', 'vi']:
        if not v.get(k):
            errors.append(f'{v["id"]}: thiếu {k}')
for v in out['vocab']:
    if not v.get('vi') or not (v.get('example') or {}).get('fr'):
        errors.append(f'{v["id"]}: từ thiếu nghĩa hoặc câu ví dụ')

for n in notes:
    print('  ' + n)
if errors:
    print('\n'.join('LỖI ' + e for e in errors))
    sys.exit(1)

os.makedirs(os.path.join(OUT, 'a2'), exist_ok=True)
for kind in out:
    with open(os.path.join(OUT, 'a2', kind + '.json'), 'w', encoding='utf-8') as f:
        json.dump({'items': out[kind]}, f, ensure_ascii=False, separators=(',', ':'))
with open(os.path.join(A1, 'manifest.json'), encoding='utf-8') as f:
    man = json.load(f)
man['packs'] = [p for p in man['packs'] if not p['id'].startswith('a2-')] + [
    {'id': 'a2-' + k, 'level': 'A2', 'type': k, 'file': 'a2/' + k + '.json'}
    for k in ['vocab', 'grammar', 'verbs', 'exercises', 'lessons']]
man['contentVersion'] = man.get('contentVersion', '0') + '+taxi2'
with open(os.path.join(OUT, 'manifest.json'), 'w', encoding='utf-8') as f:
    json.dump(man, f, ensure_ascii=False, indent=2)
print(f'Taxi 2!: {len(out["lessons"])} Leçon, {len(out["grammar"])} chủ đề, {len(out["exercises"])} bài tập, '
      f'{len(out["vocab"])} từ, {len(out["verbs"])} động từ')
