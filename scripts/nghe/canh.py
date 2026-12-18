"""Căn thời điểm từng câu thoại (chữ lấy từ sách) trong audio sách, cho phần Nghe lặp, Nghe chép, Luyện nói của mục 8.
Taxi 2!: lấy mốc thời gian từ .srt CapCut người dùng gửi (chỉ dùng thời gian và để khớp, không lấy chữ của .srt).
Taxi 1!: chưa có .srt, nên dò khoảng lặng bằng ffmpeg rồi chia theo độ dài câu; câu nào không chắc thì để trống thời gian
(app đọc câu đó bằng giọng Piper).
Chạy: python3 -I scripts/nghe/canh.py <thư mục srt có cd1, cd2>  → ENTSubtitleStudio/French/Nghe.json
"""
import json, re, sys, subprocess, unicodedata, difflib, os

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRT = sys.argv[1]

def norm_words(s):
    s = unicodedata.normalize('NFD', s.lower())
    s = ''.join(c for c in s if unicodedata.category(c) != 'Mn')
    s = s.replace("'", ' ').replace('’', ' ')
    return re.findall(r"[a-z0-9]+", s)

def dur(path):
    out = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', path],
                         capture_output=True, text=True).stdout.strip()
    return float(out)

def ts(t):
    h, m, s = t.replace(',', '.').split(':')
    return int(h) * 3600 + int(m) * 60 + float(s)

def srt_words(path):
    """Danh sách (từ, thời điểm) nội suy đều trong mỗi đoạn .srt."""
    txt = open(path, encoding='utf-8', errors='ignore').read()
    out = []
    for blk in re.split(r'\n\s*\n', txt):
        m = re.search(r'(\d+:\d+:\d+[,.]\d+)\s*-->\s*(\d+:\d+:\d+[,.]\d+)', blk)
        if not m: continue
        a, b = ts(m.group(1)), ts(m.group(2))
        body = ' '.join(l for l in blk.splitlines()[blk.splitlines().index(next(l for l in blk.splitlines() if '-->' in l)) + 1:])
        ws = norm_words(body)
        for i, w in enumerate(ws):
            out.append((w, a + (b - a) * i / max(1, len(ws)), a + (b - a) * (i + 1) / max(1, len(ws))))
    return out

def align_srt(lines, tracks):
    """tracks: [(audio, [(w,t0,t1)])]. Trả về [(audioIndex, t0, t1) | None] cho mỗi câu."""
    sw = []
    for k, (_, ws) in enumerate(tracks):
        sw += [(w, a, b, k) for w, a, b in ws]
    bw = []
    for i, l in enumerate(lines):
        bw += [(w, i) for w in norm_words(l['fr'])]
    sm = difflib.SequenceMatcher(None, [w for w, _ in bw], [w for w, *_ in sw], autojunk=False)
    hit = {}
    for blk in sm.get_matching_blocks():
        for j in range(blk.size):
            bi, si = blk.a + j, blk.b + j
            hit.setdefault(bw[bi][1], []).append(sw[si])
    res = []
    for i, l in enumerate(lines):
        n = len(norm_words(l['fr']))
        h = hit.get(i, [])
        if not h or len(h) < max(1, n * 0.34):
            res.append(None); continue
        k = max(set(x[3] for x in h), key=lambda q: sum(1 for x in h if x[3] == q))
        h = [x for x in h if x[3] == k]
        res.append([k, min(x[1] for x in h), max(x[2] for x in h)])
    return res

def silences(path, noise=-32, d=0.35):
    err = subprocess.run(['ffmpeg', '-hide_banner', '-nostats', '-i', path, '-af', f'silencedetect=noise={noise}dB:d={d}', '-f', 'null', '-'],
                         capture_output=True, text=True).stderr
    st = [float(x) for x in re.findall(r'silence_start: ([\d.]+)', err)]
    en = [float(x) for x in re.findall(r'silence_end: ([\d.]+)', err)]
    return list(zip(st, en))

def align_silence(lines, path):
    """Thử vài ngưỡng khoảng lặng (bản đọc thường có nhạc nền), giữ cách chia khớp nhất."""
    best = ([None] * len(lines), 9.0)
    for noise, d in [(-32, 0.35), (-28, 0.3), (-25, 0.25), (-22, 0.2)]:
        r, c = align_silence1(lines, path, noise, d)
        if r[0] is not None and c < best[1]: best = (r, c)
    return best

def align_silence1(lines, path, noise, dmin):
    """Đoạn có tiếng giữa các khoảng lặng; khớp câu với đoạn bằng quy hoạch động theo độ dài chữ."""
    D = dur(path)
    sil = silences(path, noise, dmin)
    segs, cur = [], 0.0
    for a, b in sil:
        if a - cur > 0.25: segs.append((cur, a))
        cur = b
    if D - cur > 0.25: segs.append((cur, D))
    if not segs: return [None] * len(lines), 0
    n, m = len(lines), len(segs)
    L = [max(4, len(l['fr'])) for l in lines]
    rate = sum(b - a for a, b in segs) / sum(L)  # giây cho mỗi ký tự, ước lượng
    INF = 1e18
    # dp[i][j]: câu 0..i-1 dùng đoạn 0..j-1 (được bỏ đoạn đầu: lời giới thiệu bài)
    dp = [[INF] * (m + 1) for _ in range(n + 1)]
    bk = [[None] * (m + 1) for _ in range(n + 1)]
    for j in range(m + 1): dp[0][j] = 0.0 if j <= 3 else INF  # bỏ tối đa 3 đoạn giới thiệu
    for i in range(1, n + 1):
        exp = L[i - 1] * rate
        for j in range(1, m + 1):
            for k in range(max(0, j - 6), j):  # một câu gồm 1-6 đoạn
                if dp[i - 1][k] >= INF: continue
                got = segs[j - 1][1] - segs[k][0]
                c = dp[i - 1][k] + abs(got - exp) / max(exp, 0.6)
                if c < dp[i][j]: dp[i][j], bk[i][j] = c, k
    # cho phép thừa đoạn ở cuối (nhạc, lời kết)
    j = min(range(max(1, m - 3), m + 1), key=lambda q: dp[n][q])
    if dp[n][j] >= INF: return [None] * n, 0
    cost = dp[n][j] / n
    out = [None] * n
    for i in range(n, 0, -1):
        k = bk[i][j]
        out[i - 1] = [0, segs[k][0], segs[j - 1][1]]
        j = k
    return out, cost

LIMIT = 0.32

def fill(res):
    """Câu không khớp được nằm giữa hai câu đã có giờ trong cùng một audio: lấy khoảng giữa hai câu đó."""
    out = list(res)
    for i, r in enumerate(out):
        if r: continue
        p = next((out[j] for j in range(i - 1, -1, -1) if out[j]), None)
        n = next((res[j] for j in range(i + 1, len(res)) if res[j]), None)
        if p and n and p[0] == n[0] and n[1] - p[2] > 0.6 and sum(1 for x in res[max(0,i-1):i+2] if not x) == 1:
            out[i] = [p[0], p[2], n[1]]
    return out

def load(book):
    d = json.load(open(os.path.join(REPO, book, 'lessons.json')))
    return d if isinstance(d, list) else d['items']

amap = json.load(open(os.path.join(REPO, 'scripts/taxi2/audio-map.json')))
tracks_out = []
stat = {'cau': 0, 'co_gio': 0}
for bookdir, root, num in [('FrenchA1/content/a1', 'FrenchA1/audio', 1), ('Taxi2/content/a2', 'Taxi2/audio', 2)]:
    for les in load(bookdir):
        for st in les['steps']:
            if 'audios' not in st or 'lines' not in st: continue
            lines = [l for l in st['lines'] if l.get('fr')]
            if not lines: continue
            auds = [a['audio'] for a in st['audios']]
            if num == 2:
                tr = []
                for a in auds:
                    cdt = amap.get(a)
                    cd, t = cdt.split('/')
                    folder = os.path.join(SRT, f'cd{cd}')
                    hit = [f for f in os.listdir(folder) if f.endswith('.srt') and re.match(r'0*(\d+)\b', f) and int(re.match(r'0*(\d+)', f).group(1)) == int(t)]
                    tr.append((a, srt_words(os.path.join(folder, hit[0])) if hit else []))
                res = [[tuple(r)] if r else [] for r in fill(align_srt(lines, tr))]
                how = 'srt'
            else:
                # Taxi 1!: mỗi bài thoại có bản đọc thường và bản đọc chậm, mỗi bản đủ các câu: căn riêng từng bản.
                per = []
                costs = []
                for a in auds:
                    r, cost = align_silence(lines, os.path.join(REPO, root, a))
                    costs.append(cost)
                    per.append(r if cost <= LIMIT else [None] * len(lines))
                how = 'lang ' + ' '.join(f'{c:.2f}' for c in costs)
                if len(auds) > 2 or not any(lab in ('Thường', 'Chậm') for lab in [x.get('label') for x in st['audios']]):
                    per = [[None] * len(lines) for _ in auds]; how = 'nhieu-doan'
                # Hai bản cùng đúng thì độ dài từng câu phải đi cùng nhau; lệch nhiều thì bỏ bản khớp kém với độ dài chữ.
                ok = [i for i in range(len(lines)) if per[0][i] and len(per) > 1 and per[1][i]]
                if len(ok) > 2:
                    import numpy as np
                    a = [per[0][i][2] - per[0][i][1] for i in ok]; b = [per[1][i][2] - per[1][i][1] for i in ok]
                    c = [len(lines[i]['fr']) for i in ok]
                    if np.corrcoef(a, b)[0, 1] < 0.6:
                        drop = 0 if np.corrcoef(a, c)[0, 1] < np.corrcoef(b, c)[0, 1] else 1
                        per[drop] = [None] * len(lines); how += f' bo{drop}'
                res = []
                for i in range(len(lines)):
                    segs = [(k, p[i][1], p[i][2]) for k, p in enumerate(per) if p[i]]
                    res.append(segs)
            D = [dur(os.path.join(REPO, root, a)) for a in auds]
            # nới đầu, cuối mỗi câu một chút cho khỏi cụt tiếng
            out = []
            for i, (l, segs) in enumerate(zip(lines, res)):
                e = {'who': l.get('who', ''), 'fr': l['fr'], 'vi': l.get('vi', '')}
                if segs:
                    e['s'] = [[k, round(max(0, a - 0.3), 2), round(min(D[k], b + 0.45), 2)] for k, a, b in segs]
                    stat['co_gio'] += 1
                stat['cau'] += 1
                out.append(e)
            tracks_out.append({
                'id': f"{les['id']}.{st['id']}", 'book': num, 'lesson': les['id'],
                'tag': les.get('tag') or (les['title_vi'].split(':')[0] + f' (Taxi {num}!)'),
                'lessonVi': les['title_vi'], 'title': st['title'],
                'audios': [f'{root}/{a}' for a in auds], 'labels': [x.get('label', '') for x in st['audios']], 'lines': out, 'how': how})
            print(f"{les['id']:14s} {st['id']:5s} {how:16s} {sum(1 for x in out if 's' in x)}/{len(out)}")
# Kiểm lần cuối: câu nào đọc nhanh vô lý (quá 30 ký tự mỗi giây) thì bỏ giờ; bài nào độ dài câu ngược với độ dài chữ thì bỏ cả bài.
import numpy as np
for t in tracks_out:
    for l in t['lines']:
        if 's' in l:
            l['s'] = [x for x in l['s'] if len(l['fr']) / max(0.1, x[2] - x[1]) <= 30]
            if not l['s']: del l['s']
    have = [l for l in t['lines'] if 's' in l]
    if len(have) > 3:
        r = np.corrcoef([l['s'][0][2] - l['s'][0][1] for l in have], [len(l['fr']) for l in have])[0, 1]
        if r < 0.4:
            for l in t['lines']: l.pop('s', None)
            print('bỏ giờ cả bài', t['id'], round(r, 2))
stat['co_gio'] = sum(1 for t in tracks_out for l in t['lines'] if 's' in l)
json.dump({'tracks': tracks_out}, open(os.path.join(REPO, 'ENTSubtitleStudio/French/Nghe.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
print('TỔNG', len(tracks_out), 'bài,', stat)
