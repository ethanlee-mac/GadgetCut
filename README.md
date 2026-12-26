# GadgetCut

**Gadget videos, cut in seconds.**

Turn a product JSON into a narrated gadget video on macOS — with your own cloned voice, your caption style, and both 16:9 and 9:16 from one project.

[한국어](README.ko.md) · [Landing page](https://ethanlee-mac.github.io/GadgetCut/) · [Download v0.7.5](https://github.com/ethanlee-mac/GadgetCut/releases/tag/v0.7.5)

> **Status: v0.7.5.** The full pipeline works end to end on macOS: import → script → voice → preview → 16:9/9:16 export. Pick JSON v2 import, optional `gadgetcut_plan` `shorts_plan.json` plan import, local Qwen3-TTS narration, shopping templates, informational layouts, the thumbnail studio, transition SFX, the chapter rail, and the View product button are in. Remaining items are tracked in [TODO](docs/TODO.md); see [CHANGELOG](docs/CHANGELOG.md) for the full history.

## Features

- Import Pick JSON v2 product JSON (title, price, images, videos, features, description)
- Paste a product link and let the app open the page and extract the data
- Import an optional `gadgetcut_plan` `shorts_plan.json` plan as a project (scene dialogue, lengths, layouts, and reference hooks/CTAs/description points)
- Add images and videos directly in the import screen — file picker, drag and drop, or drag from a browser page
- Assemble a Top N roundup from 2–10 product JSONs, one project per ranking
- Generate a scene-based script with an OpenAI-compatible provider
- Translate and dub the script (the original wording is kept and restorable)
- Synthesize narration locally with Qwen3-TTS and your own voice reference
- Edit sentences, scene order, media, and duration — no timeline UI required
- Style captions and drag them directly on the preview (16:9 and 9:16 separately)
- Toggle a safe-zone guide in the preview and set its inset (2–12 %) in Settings
- Add Gift to Me branded intro/outro cards with image or MP4 backgrounds (auto loop/trim; T-056~T-058), BGM with automatic ducking, and free public-domain music via Openverse (T-049)
- Project library in `~/Documents/GadgetCut`, one window per project (T-052)
- App-wide export queue — keep editing other projects while it runs (T-043/T-053)
- Export 1080p30 MP4 for YouTube and Shorts, plus SRT, a YouTube description, and thumbnails (T-034/T-042)
- Shopping template (hook → feature → proof → price → CTA) with hook/CTA variant matrix export
- Four informational layouts: spec cards, feature checklist, stat emphasis, and a two-line hook
- Thumbnail studio (1080×1920, three variants) and scene transition SFX with beat snap
- Chapter rail on every scene (number, keyword chip, 10-step progress) rendered identically in preview and export
- Open the real product page from the top bar with the View product button (uses Pick JSON `originalUrl`/`url`)
- Spoken-symbol settings — currency (`USD 8.11` → "8.11 dollars") and dimensions are converted for the voice only; scripts and captions keep the original text

## First run

GadgetCut does not bundle external engines or models. Set them up once; every project reuses them.

1. **Voice module (required for local narration).** Prepare the local TTS runtime in GadgetCut's own Python environment (`~/Library/Application Support/GadgetCut/tts/venv`): install MLX-Audio plus [Qwen3-TTS 12Hz 1.7B Base (bf16, MLX)](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16) — the voice model used in the demo videos. The app auto-detects common paths, and you can set the model, venv, and ffmpeg paths manually in Settings. Record or replace a 3–20 second voice reference (5–15 s recommended) in Settings → Voice; the demo videos use the creator's own recorded voice. macOS `say` is available as a fallback voice without cloning.
2. **AI provider (required for script generation).** In Settings → Script, connect any OpenAI-compatible provider: base URL, model name, and API key. The key is stored in Keychain and masked in logs and the debug panel.
3. **Product JSON / gadgetcut_plan.** Pick JSON v2 is required. A `gadgetcut_plan` `shorts_plan.json` plan is optional — the app works without `gadgetcut_plan` or the browser userscript. Sample Pick JSONs, the [`gadgetcut_plan` skill](https://ethanlee-mac.github.io/GadgetCut/downloads/gadgetcut_plan.md), and the [Pick JSON browser userscript](https://ethanlee-mac.github.io/GadgetCut/downloads/gadgetmaker-pick.user.js) are available on the [landing page](https://ethanlee-mac.github.io/GadgetCut/).
4. **Start a project.** Import the JSON (and optionally attach a plan), then generate the script, voice, preview, and export.

## Design principles

- **Script is the timeline.** One sentence = one scene card.
- **Preview equals export.** The same frame renderer drives both.
- **Local first.** Voice, media, and rendering stay on your Mac.
- **Narrow scope.** Not a general-purpose video editor.

## Requirements

- macOS 26 or later, Apple Silicon
- Xcode 26+ (build)
- Optional external engines (not bundled): MLX-Audio + Qwen3-TTS 1.7B for local voice cloning; ffmpeg; an OpenAI-compatible provider

## Download

Grab `GadgetCut-0.7.5.dmg` from [GitHub Releases](https://github.com/ethanlee-mac/GadgetCut/releases/tag/v0.7.5).

> **Signing note:** the v0.7.5 DMG is signed with an Apple Development certificate and is not notarized. On first launch, right-click the app and choose **Open**, or allow it in System Settings → Privacy & Security.

## Build

```sh
brew install xcodegen   # once
./build_and_run.sh      # generate, build, install to ~/Applications, launch
```

`./tools/install.sh` builds and installs to `~/Applications/GadgetCut.app` without launching (uses the existing Xcode project). `./build_and_run.sh --no-launch` generates, builds, and installs without launching. `NO_SIGN=1 ./build_and_run.sh` builds unsigned for local development. The app targets macOS 26+ on Apple Silicon.

## Documentation

- [Landing page](https://ethanlee-mac.github.io/GadgetCut/)
- [PRD](docs/PRD.md)
- [Plan v0.1](docs/plans/PLAN_v0.1_macos.md)
- [Plan v0.2 competitive features](docs/plans/PLAN_v0.2_competitive_features.md)
- [Import format](docs/IMPORT.md)
- [Script generation](docs/SCRIPT.md)
- [Design system](docs/DESIGN.md)
- [External interfaces](docs/api/README.md)
- [`gadgetcut_plan` skill](docs/skills/gadgetcut_plan.md)
- [Changelog](docs/CHANGELOG.md)
- [TODO](docs/TODO.md)

## License

MIT. Free.

## Disclaimer

GadgetCut is not affiliated with AliExpress, Amazon, eBay, YouTube, or any marketplace. Product images and videos belong to their respective owners; you are responsible for the rights to the media you use. If you use affiliate links, disclose them in your video description.
