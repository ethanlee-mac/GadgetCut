# GadgetCut

**Gadget videos, cut in seconds.**

Turn a product JSON into a narrated gadget video on macOS — with your own cloned voice, your caption style, and both 16:9 and 9:16 output.

[한국어](README.ko.md)

> **Status: planning.** The product plan is complete; the P0 render spike is next. The app does not build yet.

## What it will do

- Import a product JSON (title, price, images, videos, features, description)
- Generate a scene-based script with an OpenAI-compatible provider
- Synthesize narration locally with Qwen3-TTS and your own voice reference
- Edit sentences, scene order, media, and duration — no timeline required
- Style captions and drag them directly on the preview (16:9 and 9:16 separately)
- Add intro/outro clips and BGM with automatic ducking
- Export 1080p30 MP4 for YouTube and Shorts

## Design principles

- **Script is the timeline.** One sentence = one scene card.
- **Preview equals export.** The same frame renderer drives both.
- **Local first.** Voice, media, and rendering stay on your Mac.
- **Narrow scope.** Not a general-purpose video editor.

## Requirements

- macOS 26 or later, Apple Silicon
- Xcode 26+ (build)
- Optional: Qwen3-TTS 1.7B + MLX-Audio for local voice cloning; macOS `say` is the fallback

## Build

Not available yet. Planned command:

```sh
./build_and_run.sh debug macos
```

## Documentation

- [PRD](docs/PRD.md)
- [Plan v0.1](docs/plans/PLAN_v0.1_macos.md)
- [Design system](docs/DESIGN.md)
- [TODO](docs/TODO.md)

## License

MIT. Free.

## Disclaimer

GadgetCut is not affiliated with AliExpress, Amazon, eBay, YouTube, or any marketplace. Product images and videos belong to their respective owners; you are responsible for the rights to the media you use. If you use affiliate links, disclose them in your video description.
