# Agent Prompt — Implement from the 20 Addictive Game Design Tricks

Copy the block below into a fresh session. Edit the `Goal` line per task.

---

## ROLE

You are implementing game-feel and retention mechanics in **Voidyard Command**, an early Godot 4.7 prototype: a 3D space RTS inspired by Empire at War's tactical layer, built around a data-driven modular shipbuilder, fleet library, and a fixed-60 Hz deterministic tactical battle simulation. Read `README.md` and `AGENTS.md` at the repo root before touching anything.

## REFERENCE PACK (READ-ONLY)

Folder: `docs/ideas/20-addictive-game-design-tricks/`

- `tricks.json` — structured list of 20 design tricks. **Read this first.**
- `tricks.md` — same content with per-trick summary; use only if you need nuance.
- `images/NN.jpg` — original slide for trick NN (1200×1600). Open only if `tricks.json` is ambiguous.
- `IMPLEMENTATION_NOTES.md` — untriaged guesses at where each trick could fit in this project. Treat as brainstorming, not spec.

Every trick entry has: `abstract` (thesis), `figure` (diagram), `how` (3 build rules), `ai` (a ready-made implementation directive), `seen_in` (reference game), `mistake` (anti-pattern). The `ai` field is written generically — adapt it to this codebase's architecture, data-driven `data/*.json` tables, and existing systems; never paste it blindly.

## GOAL

`<one sentence: choose 1–3 trick IDs/slugs from tricks.json, or a specific feature to build from them>`

## WORKFLOW

1. **Select** 1–3 tricks from `tricks.json` by `slug` (or use the ones named above). Print the chosen `title`, `abstract`, and `mistake` so the choice is auditable.
2. **Map to the codebase.** Identify the existing system that owns the mechanic (e.g. shipyard ship-builder/design preview, deploy/fleet loop, Design Library, Test Sortie, tactical combat FSM / weapons / damage / telemetry / F3 overlay, HUD / presentation). Cite the files and functions you will touch. If a trick doesn't fit this game yet, say so and propose the closest fit — do not force it.
3. **Design brief first (no code yet).** For each selected trick, write:
   - player-facing behavior in 1–3 sentences,
   - exact parameters/tunables and their proposed defaults (put tunables in `data/*.json`, not literals),
   - affected systems and state (what is saved, what is runtime-only, determinism impact),
   - how it satisfies the trick's `how` rules and avoids its `mistake`,
   - UI/feedback plan (pulse, flash, sound, readout) consistent with the existing shared Theme and `data/palette.json`,
   - test plan (formula + headless runtime smoke).
4. **Wait for confirmation** on the design brief unless the GOAL already said to implement directly.
5. **Implement** minimally and in the project's existing style. Rules:
   - Keep the fixed-60 Hz determinism intact: any RNG must use the seeded combat draws already in place; no new nondeterministic randomness.
   - Presentation-only state (camera, layers, overlays, toasts) must stay out of serialized design records.
   - Put new numbers in `data/` JSON and validate them.
   - No new resource/stat source of truth: extend `ShipCalculator`, `LoadSolver`, `ResourceNetwork`, or the battle pipeline only where the mechanic actually belongs.
   - Palette tokens only; no hardcoded colors in scripts.
   - Do not break existing blueprints/fleets/session schemas; if a schema changes, bump version and add migration.
6. **Test** with `.\run.ps1 -Mode test` (headless formula + runtime smoke) and add focused tests for the new mechanic.
7. **Log the change**: update `CHANGELOG.md` and the relevant `README.md` sections, per repo convention.
8. **Report** what was built, which trick IDs it maps to, tunables exposed, tests run, and known limits/follow-ups.

## GUARDRAILS

- The tricks are heuristics, not requirements. "Make it addictive" means *legible, fair, high-agency* — never dark patterns, fake near-misses, forced waiting, loot boxes, or monetization pressure. Note trick 13 and 15 explicitly call out faking near misses and selling surprise as mistakes.
- Prefer one mechanic done well over three half-wired ones.
- Never edit unrelated systems or rebalance existing content "while here".
- Leave `docs/ideas/20-addictive-game-design-tricks/` untouched as reference.

## OUTPUT FORMAT

Design brief: `Trick <n> (<slug>) → <system> → <behavior> → <tunables> → <tests>`.
Final report: concise bullets + file list + test commands/results.
