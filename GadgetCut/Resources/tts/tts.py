#!/usr/bin/env python3
"""GadgetCut local TTS daemon (mlx-audio: Qwen3-TTS or VoxCPM2).

daemon:  tts.py daemon
status:  tts.py status

The model path, engine options and reference clip are sent with each request,
so the daemon never assumes a directory layout and never writes outside the
requested output. The engine is inferred from the model's config.json
(`architecture`), which keeps the Swift side free of mlx-audio internals.
"""
import contextlib
import importlib.util
import json
import os
import sys

MODELS_DIR = os.path.join(
    os.path.expanduser("~"), "Library", "Application Support", "GadgetCut", "tts", "models"
)

_LOADED = {}

# Qwen3-TTS expects a `lang_code` (not a display name). The Swift client sends
# "Korean"/"English"; accept both forms and keep the model's auto fallback.
_LANG_CODES = {
    "ko": "korean",
    "kor": "korean",
    "korean": "korean",
    "한국어": "korean",
    "en": "english",
    "eng": "english",
    "english": "english",
    "영어": "english",
    "auto": "auto",
    "": "auto",
}


def out(obj):
    print(json.dumps(obj), flush=True)


def module_available(name):
    try:
        return importlib.util.find_spec(name) is not None
    except Exception:
        return False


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
        "engines": {
            "qwen3_tts": has_mlx and module_available("mlx_audio.tts.models.qwen3_tts"),
            "voxcpm2": has_mlx and module_available("mlx_audio.tts.models.voxcpm2"),
        },
        "models_dir": MODELS_DIR,
        "models": models,
        "python": sys.version.split()[0],
    })


def resolve_source(model):
    if os.path.isabs(model):
        return model
    local = os.path.join(MODELS_DIR, model.replace("/", "__"))
    return local if os.path.isdir(local) else model


def read_architecture(path):
    """Returns the model family from config.json, e.g. 'voxcpm2'."""
    try:
        with open(os.path.join(path, "config.json"), encoding="utf-8") as handle:
            config = json.load(handle)
    except Exception:
        return ""
    value = config.get("architecture") or config.get("model_type") or ""
    return str(value).strip().lower()


def ensure_model(source):
    if source in _LOADED:
        return _LOADED[source]
    from mlx_audio.tts.utils import load_model
    # Library chatter must never pollute the JSON protocol.
    with contextlib.redirect_stdout(sys.stderr):
        loaded = load_model(source)
    _LOADED[source] = loaded
    return loaded


def write_wav(audio, sample_rate, path):
    import numpy as np
    import soundfile as sf
    array = np.array(audio)
    if array.ndim > 1:
        array = array.reshape(-1)
    sf.write(path, array, sample_rate)
    return os.path.getsize(path), len(array) / float(sample_rate)


def qwen_kwargs(req, text):
    requested_lang = str(req.get("lang_code") or req.get("language") or "auto")
    lang_code = _LANG_CODES.get(requested_lang.strip().lower(), requested_lang.strip().lower())
    kwargs = {
        "text": text,
        "lang_code": lang_code,
        "temperature": float(req.get("temperature", 0.70)),
        "top_p": float(req.get("top_p", 0.90)),
        "repetition_penalty": float(req.get("repetition_penalty", 1.5)),
    }
    if req.get("ref_audio"):
        kwargs["ref_audio"] = req["ref_audio"]
    if req.get("ref_text"):
        # The Swift client used to send the .txt path; accept both a path and
        # the transcript text. A path here is not a transcript and makes the
        # model babble, so always pass file contents when we see a file.
        ref_text = str(req["ref_text"])
        if os.path.isfile(ref_text):
            with open(ref_text, encoding="utf-8") as handle:
                ref_text = handle.read().strip()
        if ref_text:
            kwargs["ref_text"] = ref_text
    if req.get("speaker"):
        kwargs["voice"] = req["speaker"]
    top_k = int(req.get("top_k") or 0)
    if top_k > 0:
        kwargs["top_k"] = top_k
    max_tokens = int(req.get("max_tokens") or 0)
    if max_tokens > 0:
        kwargs["max_tokens"] = max_tokens
    return kwargs, {"lang_code": lang_code}


def voxcpm2_kwargs(req, text):
    """VoxCPM2 clones from audio alone and has no language or sampling knobs.

    `instruct` switches to voice-design mode; the reference clip is ignored
    there so the description is not fighting the cloned timbre.
    """
    kwargs = {"text": text}
    instruct = str(req.get("instruct") or "").strip()
    if instruct:
        kwargs["instruct"] = instruct
    elif req.get("ref_audio"):
        kwargs["ref_audio"] = req["ref_audio"]
    steps = int(req.get("inference_steps") or 10)
    kwargs["inference_timesteps"] = max(1, min(steps, 64))
    # mlx-audio clamps cfg below 2.0 internally; do it here so the UI and the
    # cache key agree with what actually runs.
    kwargs["cfg_value"] = max(2.0, float(req.get("cfg_value") or 2.0))
    warmup = int(req.get("warmup_patches") or 0)
    if warmup > 0:
        kwargs["warmup_patches"] = min(warmup, 8)
    max_tokens = int(req.get("max_tokens") or 0)
    if max_tokens > 0:
        kwargs["max_tokens"] = max_tokens
    return kwargs, {}


def cmd_synth(req):
    try:
        model = req["model"]
        text = req["text"]
        out_path = req["out"]
        source = resolve_source(model)
        architecture = read_architecture(source)
        loaded = ensure_model(source)
        sample_rate = getattr(loaded, "sample_rate", 24000)
        if architecture.startswith("voxcpm"):
            engine = "voxcpm2"
            kwargs, extra = voxcpm2_kwargs(req, text)
        else:
            engine = "qwen3_tts"
            kwargs, extra = qwen_kwargs(req, text)
        with contextlib.redirect_stdout(sys.stderr):
            results = list(loaded.generate(**kwargs))
        if not results:
            out({"ok": False, "error": "no audio generated", "engine": engine})
            return
        size, duration = write_wav(results[0].audio, sample_rate, out_path)
        payload = {
            "ok": True,
            "path": out_path,
            "duration": duration,
            "bytes": size,
            "sample_rate": sample_rate,
            "engine": engine,
            "error": "",
        }
        payload.update(extra)
        out(payload)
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
