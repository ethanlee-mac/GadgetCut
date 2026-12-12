# GadgetCut

**Gadget videos, cut in seconds.**

Turn a product JSON into a narrated gadget video on macOS — with your own cloned voice, your caption style, and both 16:9 and 9:16 output.

[한국어](README.ko.md)

> **Status: v0.2.1.** The full pipeline works end to end on macOS: import → script → voice → preview → 16:9/9:16 export. v0.2 P1 adds shopping templates, informational layouts, the thumbnail studio, and transition SFX, plus save-state badges and spoken-symbol settings (currency and dimensions). Remaining items are tracked in [TODO](docs/TODO.md).

## Features

- Import a product JSON (title, price, images, videos, features, description)
- Paste a product link and let the app open the page and extract the data
- Assemble a Top N roundup from 2–10 product JSONs, one project per ranking
- Generate a scene-based script with an OpenAI-compatible provider
- Translate and dub the script (the original wording is kept and restorable)
- Synthesize narration locally with Qwen3-TTS or VoxCPM2 and your own voice reference
- Edit sentences, scene order, media, and duration — no timeline UI required
- Style captions and drag them directly on the preview (16:9 and 9:16 separately)
- Toggle a safe-zone guide in the preview and set its inset (2–12 %) in Settings
- Add Gift to Me branded intro/outro cards with image or MP4 backgrounds (auto loop/trim), BGM with automatic ducking, and free public-domain music (T-056~T-058)
- Project library in `~/Documents/GadgetCut`, one window per project (T-052)
- App-wide export queue — keep editing other projects while it runs (T-043/T-053)
- Export 1080p30 MP4 for YouTube and Shorts, plus SRT, a YouTube description, and thumbnails (T-034/T-042)
- Shopping template (hook → feature → proof → price → CTA) with hook/CTA variant matrix export
- Four informational layouts: spec cards, feature checklist, stat emphasis, and a two-line hook
- Thumbnail studio (1080×1920, three variants) and scene transition SFX with beat snap
- Spoken-symbol settings — currency (`USD 8.11` → "8.11 dollars") and dimensions are converted for the voice only; scripts and captions keep the original text

## Design principles

- **Script is the timeline.** One sentence = one scene card.
- **Preview equals export.** The same frame renderer drives both.
- **Local first.** Voice, media, and rendering stay on your Mac.
- **Narrow scope.** Not a general-purpose video editor.

## Requirements

- macOS 26 or later, Apple Silicon
- Xcode 26+ (build)
- Optional: Qwen3-TTS 1.7B or VoxCPM2-8bit + MLX-Audio for local voice cloning; macOS `say` is the fallback

## Build

```sh
brew install xcodegen   # once
./build_and_run.sh      # build, install to ~/Applications, launch
```

`--no-launch` builds and installs only. `NO_SIGN=1` builds unsigned for local development. The app targets macOS 26+ on Apple Silicon.

## Documentation

- [PRD](docs/PRD.md)
- [Plan v0.1](docs/plans/PLAN_v0.1_macos.md)
- [Plan v0.2 competitive features](docs/plans/PLAN_v0.2_competitive_features.md)
- [Design system](docs/DESIGN.md)
- [Changelog](docs/CHANGELOG.md)
- [TODO](docs/TODO.md)

## License

MIT. Free.

## Disclaimer

GadgetCut is not affiliated with AliExpress, Amazon, eBay, YouTube, or any marketplace. Product images and videos belong to their respective owners; you are responsible for the rights to the media you use. If you use affiliate links, disclose them in your video description.
