#!/usr/bin/env python3
"""P0 매니페스트 생성 — TTS 타이밍과 샘플 미디어로 16:9/9:16 매니페스트를 만든다."""
import json
import os
import sys

out_dir = sys.argv[1] if len(sys.argv) > 1 else "/private/var/folders/3_/834_2sx92715fp4chbcwww5c0000gn/T/opencode/gc_verify"
media = sys.argv[2] if len(sys.argv) > 2 else "/private/var/folders/3_/834_2sx92715fp4chbcwww5c0000gn/T/opencode/gc_media"
tts_dir = sys.argv[3] if len(sys.argv) > 3 else "/private/var/folders/3_/834_2sx92715fp4chbcwww5c0000gn/T/opencode/gc_tts/batch"
os.makedirs(out_dir, exist_ok=True)

timings = json.load(open(os.path.join(tts_dir, "timings.json")))
rows = timings["sentences"]
gap = 0.35

scenes_meta = [
    {"image": os.path.join(media, "hero1.png"), "text": "이게 46달러라고?", "keyword": "46달러"},
    {"video": os.path.join(media, "video.mp4"), "videoStart": 10.0, "text": "USB-C 케이블 4개가 자동으로 감겨요", "keyword": "자동"},
    {"video": os.path.join(media, "video.mp4"), "videoStart": 26.0, "text": "140W PD 3.1, 맥북도 아이폰도 빠르게", "keyword": "140W"},
    {"video": os.path.join(media, "video.mp4"), "videoStart": 37.0, "text": "TFT 화면으로 충전 상태 확인", "keyword": "TFT"},
    {"image": os.path.join(media, "hero1.png"), "text": "책상 정리 끝, 4만 6천 원대", "keyword": "4만 6천"},
]

scenes = []
for i, (meta, row) in enumerate(zip(scenes_meta, rows)):
    dur = row["audio_sec"] + (gap if i < len(rows) - 1 else 0)
    scenes.append({**meta, "duration": round(dur, 3)})

total = round(sum(s["duration"] for s in scenes), 3)
base = {
    "fps": 30,
    "title": "ASOMETECH 충전 스테이션",
    "price": "USD 46.10",
    "badge": "ALIEXPRESS · ★ 4.9",
    "scenes": scenes,
}
for name, w, h in (("manifest_169.json", 1920, 1080), ("manifest_916.json", 1080, 1920)):
    m = {**base, "width": w, "height": h, "output": os.path.join(out_dir, f"p0_{'169' if w > h else '916'}.mp4")}
    with open(os.path.join(out_dir, name), "w") as f:
        json.dump(m, f, ensure_ascii=False, indent=2)
print(json.dumps({"total_sec": total, "scenes": [s["duration"] for s in scenes]}, ensure_ascii=False))
