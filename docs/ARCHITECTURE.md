# Architecture

Clawd is two programs connected by a tiny local HTTP protocol. Neither one
imports the other; the wire is the only contract.

```
┌────────────────────────── opencode server ──────────────────────────┐
│                                                                      │
│  agent events ──▶ pet.js (V2 plugin)                                  │
│  tool hooks   ──▶   │                                                │
│                     │  POST /state?pose=&cap=&ttl=                   │
└─────────────────────┼────────────────────────────────────────────────┘
                      ▼
        127.0.0.1:47831  (Clawd app, macOS)
                      │
              PetHTTPServer (Network.framework)
                      │
              PetController (30 fps)
              ├─ agent state (TTL)  ── overrides ──┐
              ├─ drives + utility action engine ───┤
              ├─ toy playback / box composite     ─┤
              └─ PetView ──────────────────────────┘
                    CGImage frames, nearest-neighbour, 3.5x
```

## Components

### `Clawd.swift` (frontend)

| Section | Responsibility |
| --- | --- |
| `Manifest` / `SpriteState` | parses `manifest.json` (row, frames, fps, loop) |
| `Assets` | finds `manifest.json` / `spritesheet.png` next to the binary or in `PET_ASSETS_DIR` |
| `SpriteSheet` | loads the PNG once via ImageIO, crops 24×24 frames, caches per pose |
| `ToyManifest` / `ToySheet` | same for `toys/toys_manifest.json`, base sheet and reactive sheet (variable frame width) |
| `AnimationPlayer` | frame timing for one pose; loop vs one-shot; one-shot overlays with return pose; hold-last-frame while pressed |
| `MusicWatcher` | polls Music/Spotify play state with `osascript` every 5 s (off the main thread) |
| `OpencodeWatcher` | polls for an `opencode` process with `pgrep` every 5 s |
| `PetWindow` / `PetView` | borderless transparent floating window; draws sprite, caption pill, toy, box, debug overlay; press/drag/right-click handling |
| `PetHTTPServer` / `PetHTTPConnection` | local HTTP server on `127.0.0.1:47831`, query/JSON parsing, `/state`, `/health`, `/poses` |
| `PetController` | the brain: drives, percepts, action utility, commitment, habituation, reflexes, toys, box-sit, window movement |
| `AppDelegate` | menu-bar item, menus (Test pose, Play with toy, Behaviours, Debug overlay), the 30 fps timer |

### The behaviour engine

Slow state (`Drives`): `energy`, `boredom`, `curiosity`, `attention`, `comfort`.

Fast state (`Percepts`): cursor position/speed/distance, cursor over pet and for
how long, music, late night, idle seconds.

Intentions (`PetAction`): `rest`, `watch`, `follow`, `pounce`, `wander`, `play`,
`flourish`, `doze`, `sleep`.

Each tick:

1. Drives evolve from rates (energy drains awake / recovers resting; boredom
   rises when unengaged; curiosity rises with nearby cursor motion and drains
   while following - habituation; attention rises when the cursor is on the pet;
   comfort drops when stared at or poked).
2. The current action is kept for its minimum duration. After that, every
   action is scored with a pure utility function and the best one wins only if
   it beats the current by a hysteresis margin.
3. The action produces a base pose; reflexes (cursor over the pet, music)
   override the pose without cancelling the intention.
4. Agent states from `pet.js` (with TTL) and manual test poses override the
   behaviour layer entirely.

`follow` is capped by habituation: after ~5 s of chasing the same cursor,
curiosity is forced low and a cooldown starts, so the pet loses interest and
walks off instead of orbiting the pointer forever.

### `pet.js` (bridge)

An opencode V2 plugin: `Plugin.define({ id, setup(ctx) })`.

- `ctx.event.subscribe({ signal })` yields the server's public event stream.
- `ctx.tool.hook("execute.before" | "execute.after")` exposes tool names.
- `ctx.session.hook("prompt")` fires on new user prompts.
- `ctx.session.get()` gives a session's creation time for the "long session" pose.

Events map to a pose vocabulary; each POST carries a TTL so the pet returns to
its own life when the agent goes quiet. A `server()` export implements a
best-effort OpenCode V1 equivalent.

### Protocol

```
POST /state?pose=<state>&cap=<caption>&ttl=<seconds>   (GET also accepted)
GET  /health   -> {"ok":true,"app":"Clawd"}
GET  /poses    -> {"ok":true,"poses":[...]}
```

Unknown poses return 404. TTL is clamped to 1–600 s. The server binds
`127.0.0.1` only.

## Design decisions

- **Native AppKit, no Electron**: ~24 MB RSS and ~1 % CPU; only redraws when a
  frame, caption or overlay changes.
- **Polling the cursor instead of event monitors**: no Accessibility
  permission needed.
- **Hit testing instead of a fully click-through window**: `hitTest` returns
  nil outside the sprite and `ignoresMouseEvents` follows the cursor, so the
  pet never blocks work behind it but stays draggable.
- **One HTTP protocol**: alternative frontends (other platforms, hardware) can
  reuse the plugin unchanged.
- **Sprites are data**: adding a state is a row in `manifest.json` plus a
  mapping in `pet.js`; adding a toy is a row in the toy sheets and manifest.
