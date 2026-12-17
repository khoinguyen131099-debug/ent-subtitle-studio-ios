#!/usr/bin/env python3
"""Nén các track của đĩa nghe Le nouveau Taxi 2 vào Taxi2/audio theo bảng audio-map.json.

Bảng: {"a2/l01/c1-02.mp3": "1/02", ...} (vế phải: số đĩa / số track, tệp "02 …mp3" trong thư mục "CD 1").
Nén giống quyển 1 (docs/lecon-prompt.md A5b của french-a1): mono, 22050 Hz, 48 kbps, chuẩn âm lượng.
Chạy: python3 scripts/taxi2/audio.py "<thư mục chứa CD 1 và CD 2>"
"""
import json, os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
src = sys.argv[1]
with open(os.path.join(ROOT, 'scripts', 'taxi2', 'audio-map.json'), encoding='utf-8') as f:
    m = json.load(f)
for dst, rel in m.items():
    out = os.path.join(ROOT, 'Taxi2', 'audio', dst)
    if os.path.exists(out):
        continue
    os.makedirs(os.path.dirname(out), exist_ok=True)
    cd, tr = rel.split('/')
    d = os.path.join(src, 'CD ' + cd)
    name = [n for n in os.listdir(d) if n.startswith(tr + ' ') and n.endswith('.mp3')][0]
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', os.path.join(d, name), '-ac', '1', '-ar', '22050',
                    '-b:a', '48k', '-af', 'loudnorm=I=-18:TP=-2:LRA=11', '-map_metadata', '-1', out], check=True)
    print(dst)
