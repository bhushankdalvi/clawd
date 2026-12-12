// pet.js
// opencode plugin: mirrors agent activity onto the Clawd desktop pet.
//
// The pet app listens on http://127.0.0.1:47831 and accepts
//   POST /state?pose=<state>&cap=<caption>&ttl=<seconds>
// Every pose name below is a state in manifest.json.
//
// Load it from opencode.jsonc:
//   { "plugins": ["./pet.js"] }
// or drop it in .opencode/plugins/.
//
// Override the pet address with CLAUDEPET_URL (or PET_URL).

import { Plugin } from "@opencode/plugin"

const PET_URL = process.env.CLAUDEPET_URL ?? process.env.PET_URL ?? "http://127.0.0.1:47831"
const REQUEST_TIMEOUT_MS = 800
const LONG_TOOL_MS = 8000
const TOOL_BURST_WINDOW_MS = 3 * 60 * 1000
const TOOL_BURST_LIMIT = 30

const TOOL_POSES = {
  read: ["reading", "reading"],
  list: ["reading", "listing"],
  grep: ["reading", "grep"],
  glob: ["reading", "glob"],
  edit: ["typing", "editing"],
  write: ["typing", "writing"],
  patch: ["typing", "patching"],
  multiedit: ["typing", "editing"],
  bash: ["building", "shell"],
  shell: ["building", "shell"],
  webfetch: ["browsing", "web"],
  websearch: ["browsing", "searching web"],
  task: ["flex", "subagent"],
  todowrite: ["typing", "planning"],
}

// Fire-and-forget state post. Resolves to an error string, or null on success.
async function postState(pose, caption = "", ttl = 15) {
  const query = `pose=${encodeURIComponent(pose)}&cap=${encodeURIComponent(caption)}&ttl=${encodeURIComponent(String(ttl))}`
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS)
  try {
    const response = await fetch(`${PET_URL}/state?${query}`, {
      method: "POST",
      signal: controller.signal,
    })
    return response.ok ? null : `HTTP ${response.status}`
  } catch (error) {
    return String(error)
  } finally {
    clearTimeout(timer)
  }
}

// Minimal mapping for the legacy OpenCode V1 event surface.
function v1PoseForEvent(event) {
  switch (event?.type) {
    case "session.created":
      return ["wave", "hi!", 6]
    case "session.idle":
      return ["celebrate", "done!", 4]
    case "session.error":
      return ["error", "something failed", 10]
    case "permission.asked":
    case "permission.updated":
      return ["ask", "permission?", 60]
    case "permission.replied":
      return event?.properties?.reply === "reject"
        ? ["sad", "permission denied", 10]
        : ["thinking", "ok", 10]
    default:
      return null
  }
}

const definition = Plugin.define({
  id: "clawd",
  async setup(ctx) {
    const log = (level, message, extra) => {
      // V2 has no public app.log method yet; use it when present and fall
      // back to the server console so unknown payloads are never swallowed.
      try {
        if (typeof ctx.app?.log === "function") {
          ctx.app.log({ service: "pet", level, message, extra })
          return
        }
      } catch {}
      if (level === "error") console.error(`[pet] ${message}`, extra ?? "")
      else console.log(`[pet] ${message}`, extra ?? "")
    }

    const send = async (pose, caption = "", ttl = 15) => {
      const error = await postState(pose, caption, ttl)
      if (error) log("warn", "pet app unreachable", { pose, error })
    }

    // ---- tool bookkeeping -------------------------------------------------

    const activeTools = new Map() // tool name -> { count, timer }
    const searchTimes = []
    const recentTools = []
    let workedSincePrompt = false

    const toolName = (event) => (typeof event?.tool === "string" ? event.tool : event?.tool?.name)

    const toolStarted = (tool, input) => {
      workedSincePrompt = true
      recentTools.push(Date.now())
      while (recentTools.length && Date.now() - recentTools[0] > TOOL_BURST_WINDOW_MS) recentTools.shift()
      if (recentTools.length > TOOL_BURST_LIMIT) {
        void send("coffee", "long grind ☕", 10)
      }

      const entry = activeTools.get(tool) ?? { count: 0, timer: null }
      entry.count += 1
      if (!entry.timer) {
        entry.timer = setTimeout(() => {
          void send("loading", `still ${tool}…`, 30)
        }, LONG_TOOL_MS)
      }
      activeTools.set(tool, entry)

      if (tool === "grep" || tool === "glob") {
        searchTimes.push(Date.now())
        while (searchTimes.length && Date.now() - searchTimes[0] > 6000) searchTimes.shift()
        if (searchTimes.length >= 3) {
          void send("searching", "digging around", 10)
          return
        }
      }

      const [pose, caption] = TOOL_POSES[tool] ?? ["thinking", tool ?? "working"]
      const detail =
        tool === "bash" && typeof input?.command === "string"
          ? input.command.slice(0, 48)
          : caption
      void send(pose, detail, 20)
    }

    const toolEnded = (tool) => {
      const entry = activeTools.get(tool)
      if (!entry) return
      entry.count -= 1
      if (entry.count <= 0) {
        clearTimeout(entry.timer)
        activeTools.delete(tool)
      }
    }

    // ---- session age ------------------------------------------------------

    const sessionStart = new Map()
    const sessionAge = async (sessionID) => {
      if (!sessionID) return 0
      if (!sessionStart.has(sessionID)) {
        let started = Date.now()
        try {
          const session = await ctx.session.get({ sessionID })
          started = session?.time?.created ?? started
        } catch {}
        sessionStart.set(sessionID, started)
      }
      return Date.now() - sessionStart.get(sessionID)
    }

    // ---- event mapping ----------------------------------------------------

    const handled = new Set([
      "session.created", "session.inbox.delivered", "session.execution.started",
      "session.execution.succeeded", "session.execution.failed", "session.execution.interrupted",
      "session.step.started", "session.step.failed", "session.retry.scheduled",
      "session.tool.failed", "session.shell.started", "session.shell.ended",
      "session.idle", "session.deleted", "permission.asked", "permission.replied",
      "form.created", "form.replied", "form.cancelled",
    ])
    const unhandledLogged = new Set()

    const handleEvent = async (event) => {
      const type = event?.type
      const sessionID = event?.data?.sessionID
      switch (type) {
        case "session.created":
          return send("wave", "hi!", 6)
        case "session.inbox.delivered":
          workedSincePrompt = false
          return send("idea", "new idea", 10)
        case "session.execution.started":
          if ((await sessionAge(sessionID)) > 3600_000) return send("coffee", "long session ☕", 10)
          return send("thinking", "thinking…", 30)
        case "session.step.started":
          return send("thinking", "thinking…", 30)
        case "session.retry.scheduled":
          return send("confused", "retrying…", 15)
        case "permission.asked":
          return send("ask", event?.data?.action ? `${event.data.action}?` : "permission?", 60)
        case "permission.replied":
          return event?.data?.reply === "reject"
            ? send("sad", "permission denied", 10)
            : send("thinking", "ok", 10)
        case "session.execution.succeeded":
          if (!workedSincePrompt) return
          workedSincePrompt = false
          return send("celebrate", "done!", 4)
        case "session.execution.failed":
        case "session.step.failed":
        case "session.tool.failed":
          return send("error", "something failed", 10)
        case "session.execution.interrupted":
          return send("sad", "interrupted", 10)
        case "session.shell.started":
          return send("building", "shell", 20)
        case "session.shell.ended":
          return send("thinking", "", 10)
        case "session.idle":
          if (!workedSincePrompt) return send("idle", "", 5)
          workedSincePrompt = false
          return send("celebrate", "done!", 4)
        case "session.deleted":
          return
        case "form.created":
          return send("ask", "your input", 60)
        case "form.replied":
        case "form.cancelled":
          return send("thinking", "", 10)
        default:
          if (type && !handled.has(type) && !unhandledLogged.has(type)) {
            unhandledLogged.add(type)
            log("debug", "unhandled event payload", { type, data: event?.data })
          }
      }
    }

    // ---- wiring -----------------------------------------------------------

    const abort = new AbortController()

    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({ signal: abort.signal })) {
          try {
            await handleEvent(event)
          } catch (error) {
            log("error", "event handler failed", { type: event?.type, error: String(error) })
          }
        }
      } catch (error) {
        if (!abort.signal.aborted) log("error", "event stream ended", { error: String(error) })
      }
    })()

    await ctx.session.hook("prompt", () => {
      workedSincePrompt = false
      void send("idea", "new idea", 10)
    })

    await ctx.tool.hook("execute.before", (event) => {
      toolStarted(toolName(event) ?? "tool", event?.input)
    })

    await ctx.tool.hook("execute.after", (event) => {
      toolEnded(toolName(event) ?? "tool")
      if (event?.status === "error") {
        void send("error", "tool failed", 10)
      } else {
        void send("thinking", "", 20)
      }
    })

    void send("wave", "hi!", 6)

    return () => {
      abort.abort()
      for (const entry of activeTools.values()) clearTimeout(entry.timer)
      activeTools.clear()
    }
  },
})

export default {
  ...definition,

  // Best-effort OpenCode V1 support: V1 hosts call `server()` and use the
  // returned hook object, V2 hosts read `id`/`setup` and ignore this.
  async server() {
    return {
      event: async (payload) => {
        const event = payload?.event ?? payload
        const mapped = v1PoseForEvent(event)
        if (mapped) void postState(...mapped)
      },
      "tool.execute.before": async (input) => {
        const [pose, caption] = TOOL_POSES[input?.tool] ?? ["thinking", input?.tool ?? "working"]
        void postState(pose, caption, 20)
      },
      "tool.execute.after": async () => {
        void postState("thinking", "", 20)
      },
    }
  },
}
