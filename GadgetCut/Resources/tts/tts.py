#!/usr/bin/env python3
"""GadgetCut local TTS daemon (mlx-audio + Qwen3-TTS). One JSON per line.

daemon:  tts.py daemon
status:  tts.py status

The model path and reference clip are sent with each request, so the daemon
never assumes a directory layout and never writes outside the requested output.
"""
import contextlib
import json
import os
import sys

MODELS_DIR = os.path.join(
    os.path.expanduser("~"), "Library", "Application Support", "GadgetCut", "tts", "models"
)

_LOADED = {}


def out(obj):
    print(json.dumps(obj), flush=True)


def cmd_status():
    try:
        import mlx_audio  # noqa: F401
        has_mlx = True
        ver = getattr(mlx_audio, "__version__", "?")
    except Exception:
        has_mlx = False
        ver = ""
    models = {}
    if os.path.isdir(MODELS_DIR):
        for name in os.listdir(MODELS_DIR):
            path = os.path.join(MODELS_DIR, name)
            if os.path.isdir(path):
                total = 0
                for dirpath, _, filenames in os.walk(path):
                    for filename in filenames:
                        try:
                            total += os.path.getsize(os.path.join(dirpath, filename))
                        except OSError:
                            pass
                models[name] = total
    out({
        "ok": True,
        "mlx_audio": has_mlx,
        "mlx_audio_version": ver,
        "models_dir": MODELS_DIR,
        "models": models,
        "python": sys.version.split()[0],
    })


def ensure_model(model):
    if model in _LOADED:
        return _LOADED[model]
    from mlx_audio.tts.utils import load_model
    if os.path.isabs(model):
        source = model
    else:
        local = os.path.join(MODELS_DIR, model.replace("/", "__"))
        source = local if os.path.isdir(local) else model
    # Library chatter must never pollute the JSON protocol.
    with contextlib.redirect_stdout(sys.stderr):
        loaded = load_model(source)
    _LOADED[model] = loaded
    return loaded


def write_wav(audio, sample_rate, path):
    import numpy as np
    import soundfile as sf
    array = np.array(audio)
    if array.ndim > 1:
        array = array.reshape(-1)
    sf.write(path, array, sample_rate)
    return os.path.getsize(path), len(array) / float(sample_rate)


def cmd_synth(req):
    try:
        model = req["model"]
        text = req["text"]
        out_path = req["out"]
        loaded = ensure_model(model)
        sample_rate = getattr(loaded, "sample_rate", 24000)
        kwargs = {"text": text, "language": req.get("language", "Korean")}
        if req.get("ref_audio"):
            kwargs["ref_audio"] = req["ref_audio"]
        if req.get("ref_text"):
            kwargs["ref_text"] = req["ref_text"]
        if req.get("speaker"):
            kwargs["voice"] = req["speaker"]
        for key in ("temperature", "top_p", "top_k", "repetition_penalty"):
            if key in req:
                kwargs[key] = req[key]
        with contextlib.redirect_stdout(sys.stderr):
            results = list(loaded.generate(**kwargs))
        if not results:
            out({"ok": False, "error": "no audio generated"})
            return
        size, duration = write_wav(results[0].audio, sample_rate, out_path)
        out({
            "ok": True,
            "path": out_path,
            "duration": duration,
            "bytes": size,
            "sample_rate": sample_rate,
            "error": "",
        })
    except Exception as exc:  # noqa: BLE001 - reported to the app as text
        out({"ok": False, "error": str(exc)})


def run_daemon():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            request = json.loads(line)
        except Exception:
            out({"ok": False, "error": "invalid JSON"})
            continue
        command = request.get("cmd")
        if command == "synth":
            cmd_synth(request)
        elif command == "status":
            cmd_status()
        elif command == "bye":
            out({"ok": True, "bye": True})
            return
        else:
            out({"ok": False, "error": "unknown command: %s" % command})


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "status":
        cmd_status()
    elif len(sys.argv) >= 2 and sys.argv[1] == "daemon":
        run_daemon()
    else:
        print("usage: tts.py status | daemon", file=sys.stderr)
        sys.exit(2)
