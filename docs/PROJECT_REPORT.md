# Project Report: Clawd

Reference notes for the CV and interviews. Everything here was built in this repository.

- Repo: https://github.com/bhushankdalvi/clawd
- Date: December 2026
- License: MIT (code); Clawd/Claude mascot art is a fan work, not affiliated with Anthropic

## One-liner

Clawd is a native macOS desktop pet that reacts to opencode, an AI coding agent:
a 30 fps AppKit sprite renderer with a drives/utility behaviour engine, fed over a
local HTTP protocol by an opencode plugin written in TypeScript/JavaScript.

## Stack

Swift / AppKit / CoreGraphics / ImageIO / Network.framework on the frontend;
JavaScript on the opencode V2 plugin API on the bridge side. Zero third-party
runtime dependencies. Built with `swiftc -O`.

## Scale

- ~1,930 lines of Swift in one file, ~300 lines of plugin JS.
- 34 animated pet states, 15 base toys, 6 reactive toy animations.
- 24 MB RSS, ~1% CPU at 30 fps.
- 13 commits from first version to published repo; demo GIF, architecture doc,
  npm-ready plugin package and MIT license included.

## What it does

Pet behaviour (no agent needed):
- Wanders anywhere on screen, preferring areas away from the middle of the screen.
- Follows the cursor when curious, paws at it when caught, then gets bored after
  about 5 seconds and walks off (habituation, not a timer hack).
- Pounces when the cursor moves fast; happy on hover, shy when stared at, squish
  on click, love on double-click, angry when poked repeatedly.
- Press-and-hold squishes it; dragging moves it anywhere and it resettles after.
- Dances while music plays, naps more at night, sleeps (sometimes curled in a
  cardboard box) and wakes when the mouse moves.
- Pulls out one of 15 toys and plays with them: rolling toys travel and bounce,
  toys hop when batted, the laser dot darts around.

Agent monitoring (opencode plugin):
- Maps agent lifecycle events and tool calls to poses with TTLs: thinking,
  reading, typing, building, browsing, searching, loading, flex (subagent),
  confused (retry), ask (permission), error, sad, celebrate, idea, coffee
  (long session), wave.
- Falls back to pet behaviour when the agent goes quiet.

## Technical highlights (the parts worth talking about)

1. Behaviour engine: five slow "drives" (energy, boredom, curiosity, attention,
   comfort) and nine actions scored by pure utility functions, with minimum
   commitment times and hysteresis so the pet never flickers between poses.
   Habituation (curiosity decaying while following the same cursor) produces
   "follows until bored" as an emergent rule instead of a special case.
2. Two-process architecture: the pet app and the agent bridge only share a
   three-endpoint HTTP protocol (`/state`, `/health`, `/poses`), so alternative
   frontends (other platforms, hardware) can reuse the same plugin.
3. Native rendering pipeline: ImageIO loads one sprite sheet, frames are cropped
   and cached per pose, drawn with nearest-neighbour interpolation at 3.5x for
   crisp pixel art, with horizontal mirroring limited to prop-free poses.
4. Window interaction model: borderless transparent floating window that is
   click-through everywhere except the sprite (`hitTest`), so the pet never
   blocks work behind it but stays draggable.
5. Data-driven states and toys: adding a state is a manifest row plus a plugin
   mapping; toys come from two sprite sheets and a manifest (base + reactive
   animations with per-row frame widths).
6. Agent-event mapping: opencode V2 event stream subscription plus tool and
   prompt hooks, with TTL-based state handoff and a best-effort V1 shim.

## Timeline (git history)

| Commit | Change |
| --- | --- |
| 4c95dcd | First version: macOS sprite pet with opencode plugin |
| 7eb193c | Press-and-hold squish and drag-to-move |
| 2013df4 | Toy system: toy sheets, manifest, play action |
| 01393dc | Toys: higher play frequency, menu trigger, debug info |
| 6dfdfe8 | Toys: rolling motion, hopping, pose reacts to toy |
| 34f0a28 | Personality tuning: 5 s follow limit, center-avoiding wander, toy cooldown, night naps, box-sit, busy blink, right-click menu, faster walking with easing and breathing |
| 7d6b063 | Box-sit test menu and logging |
| 53f6a1d | Mirror only prop-free poses; never mirror toy, box or caption |
| 82d2b7d | Box-sit placement verified against a pixel-exact reference spec |
| 704a5f7 | Merge box reference files into toys/ |
| b64bceb | Toy under paw beat; laser dot darts in 2D |
| a1a1707 | Package plugin for npm, V1 shim, architecture doc, LICENSE |
| b99464e | Demo GIF in README |

## Problems solved (interview stories)

- Twitchy cursor chase: the original follow logic retriggered on every speed
  threshold crossing and walked in place. Replaced with a committed pounce
  (wiggle -> walk burst -> cooldown) and later a 5 s habituation cap.
- Toys never visible: agent poses held for 30 s at a time and always won over
  pet behaviour, so play actions could start and finish hidden. Diagnosed from
  logs and priority order; fixed with higher play utility, a menu trigger, and
  logging.
- Mirroring props: flipping every pose also flipped the wave hand, the
  celebration tick and the box. Restricted mirroring to a whitelist of
  prop-free poses.
- Box-sit placement: could not verify visually, so a pixel-exact reference
  spec (composite PNGs + offsets) was generated and used to reconstruct and
  diff the composite - found the box was 1 sprite pixel too high.
- Plugin loading in opencode V2: a configured plugin must be a directory, not
  a single file; restructured to `pet/` with an `index.js` entrypoint.

## Known limits / future work

- Frontend is macOS-only (AppKit); the plugin and protocol are cross-platform.
- Box-sit uses a fixed box size for Clawd's 16 px body.
- Ideas: carrying toys while wandering, sleep sequence staging, walk fps tied to
  speed, keyboard toy for typing feedback, sound, Windows/Linux frontend,
  published npm package.

## CV bullets (draft)

> Clawd - native macOS desktop pet for AI coding agents (Swift/AppKit + opencode plugin)
> - Built a native, no-Electron ambient agent monitor at ~24 MB RAM and ~1% CPU with a 30 fps pixel-art sprite renderer.
> - Designed a local HTTP state protocol and a cross-platform opencode plugin mapping agent events (tool calls, permissions, retries, idle) to pet states.
> - Implemented a drives/utility behaviour engine with habituation and action commitment, plus a 15-toy interactive animation system.

## Notes on authorship

Design, tuning and the art direction are mine; the code was written with an AI
coding agent (opencode) in this repository, which is worth stating plainly if
asked. I can walk through every subsystem: the drives math, the plugin event
mapping, the renderer, and the box-sit verification.
