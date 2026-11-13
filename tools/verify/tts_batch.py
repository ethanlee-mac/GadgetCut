#!/usr/bin/env python3
"""P0 TTS 검증 — 기존 Qwen3-TTS 데몬을 읽기 전용으로 사용해 문장별 RTF를 측정한다."""
import json
import os
import subprocess
import sys
import time
import wave

VENV = os.path.expanduser("~/Library/Application Support/GadgetMaker/tts/venv/bin/python")
TTS = "/Users/lee/Documents/Apps/GiftToMe/apps/mac/Sources/GadgetMaker/Resources/tts/tts.py"
MODEL = "mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16"
REF_AUDIO = os.path.expanduser("~/Library/Application Support/GadgetMaker/tts/voice-ref/ref.wav")
REF_TEXT = "안녕하세요. 작은 펌프 하나가 라이딩 중 타이어를 살려줘요. 휴대하기 좋은 미니 핸드 펌프예요."

SENTENCES = [
    "이게 46달러라고? 140와트 충전 스테이션이에요.",
    "USB-C 케이블 네 개가 자동으로 감기고, TFT 화면으로 충전 상태를 보여줍니다.",
    "맥북 프로도 아이폰도 PD 3.1로 빠르게 충전할 수 있어요.",
    "책상 위가 한 번에 정리되는데, 가격은 4만 6천 원대입니다.",
    "링크는 설명란에 있어요. 다음 가젯에서 만나요.",
]

OUT = sys.argv[1] if len(sys.argv) > 1 else "/private/var/folders/3_/834_2sx92715fp4chbcwww5c0000gn/T/opencode/gc_tts/batch"
os.makedirs(OUT, exist_ok=True)

p = subprocess.Popen(
    [VENV, TTS, "daemon"],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    text=True, bufsize=1,
)
rows = []
for i, text in enumerate(SENTENCES):
    wav = os.path.join(OUT, f"s{i+1:02d}.wav")
    req = {
        "cmd": "synth", "model": MODEL, "text": text, "out": wav,
        "language": "Korean", "ref_audio": REF_AUDIO, "ref_text": REF_TEXT,
    }
    t0 = time.time()
    p.stdin.write(json.dumps(req, ensure_ascii=False) + "\n")
    p.stdin.flush()
    line = p.stdout.readline().strip()
    wall = time.time() - t0
    try:
        r = json.loads(line)
    except Exception:
        r = {"ok": False, "error": line[:300]}
    rows.append({
        "index": i + 1, "text": text, "ok": r.get("ok", False),
        "wav": wav, "audio_sec": r.get("duration", 0),
        "wall_sec": round(wall, 3),
        "rtf": round(wall / r["duration"], 3) if r.get("duration") else None,
        "error": r.get("error", ""),
    })
    print(json.dumps(rows[-1], ensure_ascii=False), flush=True)

try:
    p.stdin.write('{"cmd":"bye"}\n')
    p.stdin.flush()
    p.wait(timeout=10)
except Exception:
    p.kill()

# 문장 사이 0.35초 무음으로 합치기
gap = 0.35
with wave.open(os.path.join(OUT, "s01.wav"), "rb") as w0:
    params = w0.getparams()
combined = os.path.join(OUT, "narration.wav")
with wave.open(combined, "wb") as out:
    out.setparams(params)
    silence = b"\x00\x00" * int(params.framerate * gap) * params.nchannels
    for i, row in enumerate(rows):
        with wave.open(row["wav"], "rb") as w:
            out.writeframes(w.readframes(w.getnframes()))
        if i < len(rows) - 1:
            out.writeframes(silence)

total = 0.0
with wave.open(combined, "rb") as w:
    total = w.getnframes() / float(w.getframerate())

summary = {
    "model": MODEL,
    "sentences": rows,
    "audio_total_sec": round(total, 3),
    "wall_total_sec": round(sum(r["wall_sec"] for r in rows), 3),
    "rtf_total": round(sum(r["wall_sec"] for r in rows) / total, 3) if total else None,
    "combined_wav": combined,
}
with open(os.path.join(OUT, "timings.json"), "w") as f:
    json.dump(summary, f, ensure_ascii=False, indent=2)
print(json.dumps({k: v for k, v in summary.items() if k != "sentences"}, ensure_ascii=False))
