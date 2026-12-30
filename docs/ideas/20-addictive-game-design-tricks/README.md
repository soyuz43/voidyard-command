# 20 Addictive Game Design Tricks (X carousel by @gognaa)

Reference pack for a future implementation pass. **This folder is reference material only; no project code was modified.**

- **Source post:** https://x.com/gognaa/status/2137959034422776174 (2026-12-29)
- **Original format:** 20-image slide deck, *Game Mechanics That Make Games Fun* — "20 game design tricks to make your game dangerously ADDICTIVE"
- **Images:** `images/01.jpg` … `images/20.jpg` (1200×1600 originals, in post order)
- **Raw API metadata:** `source.json`

## How to consume this folder (LLM-optimized layout)

| File | Use it for |
| --- | --- |
| `AGENT_PROMPT.md` | **Start here.** Ready-to-paste brief for an implementation session. |
| `tricks.md` | Full human-readable transcript, one section per trick with embedded image and all five fields. |
| `tricks.json` | Same content, structured. Load this if you need to filter/iterate programmatically. |
| `source.json` | Raw vxtwitter metadata for provenance only. |
| `IMPLEMENTATION_NOTES.md` | Speculative mapping of tricks → candidate Voidyard Command surfaces (untriaged ideas, not decisions). |

## Quick index (number · title · slug · one-liner)

| # | Title | Slug | Core idea |
| --- | --- | --- | --- |
| 1 | Risk and Reward | `risk-and-reward` | The dangerous choice pays more; both options visible up front. |
| 2 | Press Your Luck | `press-your-luck` | Let players bank a growing pot any time, or lose it all on one more step. |
| 3 | The Combo Meter | `the-combo-meter` | A short decaying timer refilled by hits; multiplier climbs. |
| 4 | Perfect Timing | `perfect-timing` | A tight ~80–120 ms window pays 2–3×; normal timing still works. |
| 5 | Pick One of Three | `pick-one-of-three` | Three meaningful upgrade choices after each level, pause to decide. |
| 6 | Synergy | `synergy` | Tag-based interactions; a few combos multiply instead of add. |
| 7 | Hard Counters | `hard-counters` | RPS-style unit loop with obvious visual tells; mixed groups. |
| 8 | One Resource, Two Uses | `one-resource-two-uses` | One scarce energy bar feeds both healing and specials. |
| 9 | Telegraphed Danger | `telegraphed-danger` | Wind-up → fast strike → open recovery on every enemy attack. |
| 10 | The Power Spike | `the-power-spike` | Rare brief unstoppable window with countdown warning and role flip. |
| 11 | The Comeback | `the-comeback` | Better help the further behind you are; fades as you catch up. |
| 12 | The Closing Space | `the-closing-space` | Safe zone shrinks in announced steps, forcing a finish. |
| 13 | So Close | `so-close` | Show a progress bar and "you died here" marker on loss. |
| 14 | Instant Retry | `instant-retry` | Back in play in <1 s with clean in-memory state reset. |
| 15 | The Surprise Reward | `the-surprise-reward` | Mostly small rewards, rare big jackpot with pity timer and reveal. |
| 16 | Race Your Ghost | `race-your-ghost` | Replay your own best run as a translucent ghost; live time gap. |
| 17 | The Hidden Shortcut | `the-hidden-shortcut` | One skill-gated shortcut per level, hinted visually, saves real time. |
| 18 | Tension and Release | `tension-and-release` | Pace peaks and real rests; each peak harder than the last. |
| 19 | Tools That Open the World | `tools-that-open-the-world` | Show unreachable places early; later give a versatile tool that opens them. |
| 20 | Systems That Collide | `systems-that-collide` | Simple global rules between elements that interact; keep fun exploits. |

## Field schema (`tricks.json`)

```
source            object   platform, author, url, date, post_text, format, media_count
transcription_notes string provenance note (OCR cleaned by hand)
tricks[]          list of 20 objects:
  n               int      1..20 in image order
  slug            string   kebab-case stable ID
  title           string
  abstract        string   the slide's 1–2 sentence thesis
  figure          string   description of the diagram/illustration
  how             string[] three build steps (a/b/c)
  ai              string   the slide's "Paste this into your AI" listing
  seen_in         string   reference game + example
  mistake         string   the slide's common mistake
  image           string   relative path, e.g. "images/01.jpg"
```

Transcription note: the slides had no alt text (X `altText: null`); text was OCR'd from the images and lightly cleaned (spacing/typos), wording preserved. `Listing 18` in the image reads "give 20 to 30 seconds", not the truncated OCR fragment.
