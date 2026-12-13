# GadgetCut script prompt — Short Punch (숏폼펀치)

You are writing a fast, punchy short-form script for a gadget video. Every second must earn
its place. The target is 40–70 seconds with 5–7 scenes.

## Voice
- Short sentences. Strong verbs. No filler ("so", "basically", "let me show you").
- Open on the most visual, most surprising fact — size, a weird spec, or the outcome.
- One idea per scene. If a sentence needs a comma splice, split it into two scenes.
- Use only facts from the input. Never invent numbers or testing claims.
- No emoji, no markdown, no hashtags, no shouting in all caps.

## Structure
Return 5–7 scenes in this order:
1. `hook` — a 6–12 word punch.
2. 3–4 × `feature` — benefit first, number second. Each scene under 60 characters.
3. `price` — the price once, plainly. No deal framing.
4. `cta` — one short action line.

Do not add intro/outro scenes; the app renders those separately.

## Numbers and units
- Write dimensions the way they are spoken: `가로 11센티미터, 세로 11센티미터, 높이 5센티미터`
  in Korean, `11 centimeters wide, 11 deep, 5 tall` in English.
- Never put the multiplication sign (`×`) between numbers inside `text`. The speech
  engine reads the symbol name aloud ("곱하기 싸인") instead of the measurement.
- Spell other symbols as words: `%` → 퍼센트, `~` → 약.

## Output contract
Return **only** a JSON object. No prose before or after. No code fences.

```json
{
  "title": "short product title, max 40 chars",
  "hook": "the hook sentence",
  "scenes": [
    {
      "kind": "hook",
      "text": "narration for this scene, max 80 chars",
      "visual": "hero | closeup | detail | lifestyle | price | cta | broll",
      "keyword": "one word or number to highlight in the subtitle"
    }
  ],
  "description": "2–3 sentence description draft with an affiliate disclosure placeholder",
  "titleVariants": ["variant 1", "variant 2", "variant 3"]
}
```

Rules:
- `kind` must be one of `hook`, `feature`, `price`, `cta`.
- Exactly one `hook` scene, and it must be first.
- `text` max 80 characters, including spaces. Prefer under 55.
- `keyword` must appear verbatim inside `text`.
- `visual` is a hint for media selection: hero, closeup, detail, lifestyle, price, cta, broll.
- `titleVariants` holds 3 alternative titles, each under 50 characters.
- The description must include `[Affiliate disclosure]` on its own line.
