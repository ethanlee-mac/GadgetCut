#!/usr/bin/env python3
"""P0 오디오 먹싱 — 2패스 loudnorm(-14 LUFS) 후 AAC 48kHz stereo로 합친다."""
import json
import re
import subprocess
import sys

video, audio, out = sys.argv[1], sys.argv[2], sys.argv[3]

# 1패스: 측정
measure = subprocess.run(
    ["ffmpeg", "-hide_banner", "-nostats", "-i", audio,
     "-af", "loudnorm=I=-14:TP=-1.5:LRA=11:print_format=json", "-f", "null", "-"],
    capture_output=True, text=True,
)
m = re.search(r"\{[^{}]*\"input_i\"[^{}]*\}", measure.stderr, re.S)
if not m:
    print("loudnorm measure failed:\n" + measure.stderr[-2000:])
    sys.exit(1)
stats = json.loads(m.group(0))
print(json.dumps({k: stats[k] for k in ("input_i", "input_tp", "input_lra", "input_thresh", "target_offset")}))

# 2패스: 선형 정규화로 먹싱 (비디오는 재인코딩하지 않는다)
flt = (
    "loudnorm=I=-14:TP=-1.5:LRA=11"
    f":measured_I={stats['input_i']}:measured_TP={stats['input_tp']}"
    f":measured_LRA={stats['input_lra']}:measured_thresh={stats['input_thresh']}"
    f":offset={stats['target_offset']}:linear=true"
)
cmd = [
    "ffmpeg", "-v", "error", "-y", "-i", video, "-i", audio,
    "-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy",
    "-af", flt, "-ar", "48000", "-ac", "2", "-c:a", "aac", "-b:a", "192k",
    "-movflags", "+faststart", "-shortest", out,
]
r = subprocess.run(cmd, capture_output=True, text=True)
if r.returncode != 0:
    print("mux failed:\n" + r.stderr[-2000:])
    sys.exit(1)
print("muxed", out)