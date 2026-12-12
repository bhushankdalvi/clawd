# Clawd

A macOS menu-bar desktop pet that reacts to [opencode](https://opencode.ai) activity.
It is a native AppKit app (no Electron) that draws a pixel-art sprite sheet and
drives a small behaviour engine, plus an opencode plugin that feeds it agent
states over a local HTTP endpoint.

Unofficial fan project. Not affiliated with or endorsed by Anthropic.

<!-- Demo: capture the pet and drop it at docs/demo.gif, then uncomment:
![Clawd](docs/demo.gif)
-->

## What it does

**As a pet**

- Wanders anywhere on screen, pausing to look around.
- Follows the cursor when curious, then gets bored and goes back to wandering
  (habituation), or pounces when the cursor moves fast.
- Happy on hover, shy when stared at, squish on click, love on double-click,
  angry when poked too much.
- Press and hold to squish it, then drag it anywhere on screen; it stays put
  for a few seconds after you drop it.
- Dances while music plays (Music / Spotify), gets sleepy at night, sleeps after
  a long quiet spell and wakes when the mouse moves.
- Occasionally pulls out one of the 15 pixel-art toys (yarn, ball, mouse, feather
  wand, laser, box, fish, bell, cushion, hammer, button, duck, balloon, paper
  ball) and plays with it; yarn, ball and the feather wand use their reactive
  animations.

**As an agent monitor** (with `pet.js` loaded)

- Maps opencode events to poses: thinking, reading, typing, building, browsing,
  searching, loading, flex (subagent), confused (retry), ask (permission), error,
  sad, celebrate, idea (new prompt), coffee (long session), wave (launch).
- Agent states hold for a TTL, then the pet goes back to being a pet.

## Layout

| File | Purpose |
| --- | --- |
| `Clawd.swift` | the whole macOS app (window, sprite renderer, behaviour engine, HTTP server) |
| `pet/pet.js` | opencode plugin implementation (V2, with a best-effort V1 `server()` export) |
| `pet/index.js` | plugin entrypoint (opencode V2 loads plugin directories) |
| `pet/package.json` | npm package metadata (`opencode-clawd-pet`) |
| `pet.js` | convenience re-export of `pet/pet.js` |
| `spritesheet.png`, `manifest.json` | art and animation metadata |
| `toys/` | toy spritesheets, reactive animations and their manifest |
| `generate_sprites.py` | source of the art (regenerate the sheet with it) |
| `install.sh` | installs the plugin globally for opencode |
| `docs/ARCHITECTURE.md` | how the pieces fit together |

## Build and run

```sh
swiftc -O Clawd.swift -o Clawd
./Clawd
```

Keep `spritesheet.png` and `manifest.json` next to the binary (or set
`PET_ASSETS_DIR`). The app lives in the menu bar: click the icon for
**Test pose**, **Behaviours**, **Debug overlay**, position reset and quit.

## Plugin

Local (this project only): add the plugin directory to `opencode.json`:

```json
{ "plugins": ["./pet"] }
```

Global (every opencode project):

```sh
./install.sh
```

This copies `pet/pet.js` into `~/.config/opencode/plugins/clawd/` and registers it
in `~/.config/opencode/opencode.json`. OpenCode watches its config and reloads
the plugin automatically. Re-run `install.sh` after editing the plugin.

The plugin package in `pet/` is publishable (`npm publish` from `pet/`); it
targets opencode V2 and falls back to a minimal V1 hook set.

## HTTP protocol

The app listens on `127.0.0.1:47831`:

```sh
# drive a state
curl "http://127.0.0.1:47831/state?pose=thinking&cap=thinking&ttl=20"

# inspect
curl http://127.0.0.1:47831/health
curl http://127.0.0.1:47831/poses
```

`pose` must be a state from `manifest.json`; `cap` is the caption shown in the
pill; `ttl` is how long (seconds) the state holds before pet behaviour resumes.

## Behaviour model

Instead of an if-chain, the pet keeps five slow drives (`energy`, `boredom`,
`curiosity`, `attention`, `comfort`) and picks one of nine actions
(`rest`, `watch`, `follow`, `pounce`, `wander`, `play`, `flourish`, `doze`,
`sleep`) by utility. Curiosity spikes on fast cursor moves and direction
changes, and decays while following the same cursor, which is what produces
"follow until bored". Actions have a minimum commitment time and only switch
when another action wins by a hysteresis margin, so poses don't flicker.

Turn on **Debug overlay** in the menu bar to see the drives and the winning
action live.
