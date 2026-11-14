#!/usr/bin/env python3
"""Verify the TTS sidecar contract for both engines (Qwen3-TTS, VoxCPM2).

Runs the bundled `tts.py` as a daemon and prints one JSON line per synthesis.
Read-only: it writes WAVs only into the given output directory.

    python3 tools/verify/tts_engines.py [out_dir]
"""
import json
import os
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
VENV = os.path.join(HOME, "Library/Application Support/GadgetCut/tts/venv")
TTS = os.path.join(os.path.dirname(__file__), "..", "..", "GadgetCut", "Resources", "tts", "tts.py")
TTS = os.path.abspath(TTS)
QWEN = os.path.join(HOME, "Documents/Files/TTS-MLX-Audio-Models/Qwen3-TTS-12Hz-1.7B-Base-MLX")
VOX = os.path.join(HOME, "Documents/Files/TTS-MLX-Audio-Models/VoxCPM2-8bit-MLX")
REF_AUDIO = os.path.join(HOME, "Library/Application Support/GadgetCut/tts/voice-ref/ref.wav")
REF_TEXT = os.path.join(HOME, "Library/Application Support/GadgetCut/tts/voice-ref/ref.txt")

TEXT = "이게 46달러라고? 140와트 충전 스테이션이에요."
OUT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "/tmp/gadgetcut-tts-engines")
os.makedirs(OUT, exist_ok=True)


def main():
    python = os.path.join(VENV, "bin/python")
    if not os.path.isfile(python):
        print(json.dumps({"ok": False, "error": "venv python missing"}))
        return 1

    proc = subprocess.Popen(
        [python, TTS, "daemon"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        text=True, bufsize=1,
    )

    def request(payload):
        started = time.time()
        proc.stdin.write(json.dumps(payload, ensure_ascii=False) + "\n")
        proc.stdin.flush()
        line = proc.stdout.readline().strip()
        wall = round(time.time() - started, 2)
        try:
            result = json.loads(line)
        except Exception:
            result = {"ok": False, "error": line[:300]}
        result["wall_sec"] = wall
        return result

    status = request({"cmd": "status"})
    print(json.dumps({"step": "status", "engines": status.get("engines"),
                      "mlx_audio": status.get("mlx_audio_version"),
                      "python": status.get("python")}, ensure_ascii=False))

    cases = [
        ("qwen", {
            "cmd": "synth", "engine": "qwen", "model": QWEN, "text": TEXT,
            "out": os.path.join(OUT, "qwen.wav"),
            "language": "Korean", "ref_audio": REF_AUDIO, "ref_text": REF_TEXT,
            "temperature": 0.70, "top_p": 0.90, "repetition_penalty": 1.5,
            "top_k": 40, "max_tokens": 512,
        }),
        ("vox-clone", {
            "cmd": "synth", "engine": "voxcpm2", "model": VOX, "text": TEXT,
            "out": os.path.join(OUT, "vox-clone.wav"),
            "ref_audio": REF_AUDIO, "inference_steps": 10, "cfg_value": 2.0,
        }),
        ("vox-design", {
            "cmd": "synth", "engine": "voxcpm2", "model": VOX,
            "text": "안녕하세요, 가제트 컷입니다.", "out": os.path.join(OUT, "vox-design.wav"),
            "ref_audio": REF_AUDIO,
            "instruct": "A friendly Korean man in his thirties, bright product-review voice",
            "inference_steps": 10, "cfg_value": 2.0, "warmup_patches": 1,
        }),
    ]

    rows = []
    for name, payload in cases:
        result = request(payload)
        row = {
            "case": name,
            "ok": result.get("ok", False),
            "engine": result.get("engine"),
            "audio_sec": round(result.get("duration", 0), 2),
            "sample_rate": result.get("sample_rate"),
            "wall_sec": result.get("wall_sec"),
            "rtf": round(result["wall_sec"] / result["duration"], 3)
            if result.get("duration") else None,
            "error": result.get("error", ""),
        }
        rows.append(row)
        print(json.dumps(row, ensure_ascii=False))

    try:
        proc.stdin.write('{"cmd":"bye"}\n')
        proc.stdin.flush()
        proc.wait(timeout=10)
    except Exception:
        proc.kill()
    return 0 if all(row["ok"] for row in rows) else 1


if __name__ == "__main__":
    sys.exit(main())
