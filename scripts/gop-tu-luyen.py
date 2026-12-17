#!/usr/bin/env python3
"""Gộp bài tự luyện từng Leçon (scripts/tu-luyen/*.json) thành ENTSubtitleStudio/French/TuLuyen.json và kiểm tra.

Mỗi câu: t = "chon" (chọn đáp án, a là số thứ tự trong o) hoặc "viet" (tự viết, a là các đáp án chấp nhận),
q = đề, fr = câu tiếng Pháp đầy đủ, vi = dịch nghĩa, why = giải thích.
"""
import json, glob, os, sys
here = os.path.dirname(os.path.abspath(__file__))
order = ['a1.lesson.%d' % i for i in [1,2,3,4,5,6,7,8,9,10,11,13,14,15,17,18,19,35]] + ['a1.lesson.mau']
lessons = []
for f in sorted(glob.glob(os.path.join(here, 'tu-luyen', '*.json'))):
    lessons += json.load(open(f, encoding='utf-8'))
ids = [l['lesson'] for l in lessons]
missing = set(order) - set(ids)
if missing: sys.exit('Thiếu Leçon: %s' % missing)
# Taxi 2!: a2.lesson.N, xếp sau Taxi 1! theo số bài.
order += sorted({i for i in ids if i.startswith('a2.lesson.')}, key=lambda i: int(i.split('.')[-1]))
lessons.sort(key=lambda l: order.index(l['lesson']))
# Ghi rõ quyển sau mỗi "Leçon N" trong đề, dịch và giải thích (giống TaxiBooks.mark của app).
import re
core = r"(Leçons? (?>\d+(?:\s*(?:đến|à|và|–|-|,)\s*\d+)*))"
inner = re.compile(r"\(" + core + r"\)")            # "(Leçon 7)" → "(Leçon 7, Taxi 2!)"
pat = re.compile(core + r"(?!\s*(?:\(|,\s*)Taxi)")  # "Leçon 7" → "Leçon 7 (Taxi 2!)"
for l in lessons:
    b = 2 if l['lesson'].startswith('a2.') else 1
    for it in l['items']:
        for k in ('q', 'vi', 'why'):
            t = inner.sub(lambda m: '(%s, Taxi %d!)' % (m.group(1), b), it[k])
            it[k] = pat.sub(lambda m: m.group(1) + ' (Taxi %d!)' % b, t)
total = 0
for l in lessons:
    for it in l['items']:
        total += 1
        assert it['t'] in ('chon', 'viet'), it
        for k in ('q', 'fr', 'vi', 'why'): assert it[k].strip(), (l['lesson'], it['q'])
        if it['t'] == 'chon':
            assert isinstance(it['a'], int) and 0 <= it['a'] < len(it['o']), it['q']
            assert len(set(it['o'])) == len(it['o']), it['q']
        else:
            assert isinstance(it['a'], list) and it['a'], it['q']
    print(l['lesson'], len(l['items']))
out = os.path.join(here, '..', 'ENTSubtitleStudio', 'French', 'TuLuyen.json')
json.dump({'version': 1, 'lessons': lessons}, open(out, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
print('Tổng', total, 'câu →', os.path.normpath(out))
