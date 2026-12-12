// Clawd.swift
// A macOS menu-bar desktop pet that renders the sprite sheet in this folder
// and reacts to opencode activity posted to http://127.0.0.1:47831/state
//
// Build:  swiftc -O Clawd.swift -o Clawd
// Assets: spritesheet.png + manifest.json next to the binary (or PET_ASSETS_DIR)

import AppKit
import Foundation
import ImageIO
import Network

// MARK: - Errors

enum PetError: Error, CustomStringConvertible {
    case missing(String)
    case bad(String)

    var description: String {
        switch self {
        case .missing(let name): return "missing asset: \(name)"
        case .bad(let what): return "invalid asset: \(what)"
        }
    }
}

// MARK: - Manifest

struct Manifest: Decodable {
    struct StateEntry: Decodable {
        let row: Int
        let frames: Int?
        let fps: Double?
        let loop: Bool?
        let category: String?
        let trigger: String?
    }

    let frameSize: [Int]?
    let framesPerState: Int?
    let states: [String: StateEntry]
}

struct SpriteState {
    let name: String
    let row: Int
    let frames: Int
    let fps: Double
    let loop: Bool
    let category: String
    let trigger: String
}

// MARK: - Asset lookup

enum Assets {
    static var directory: URL {
        if let env = ProcessInfo.processInfo.environment["PET_ASSETS_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        if let exe = Bundle.main.executableURL {
            return exe.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }

    static func url(_ name: String) -> URL? {
        let candidates = [
            directory.appendingPathComponent(name),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(name),
        ]
        for candidate in candidates where FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        return nil
    }
}

// MARK: - Sprite sheet

final class SpriteSheet {
    let image: CGImage
    let frameSize: CGSize
    private var cache: [String: [CGImage]] = [:]

    init?(url: URL, frameWidth: CGFloat, frameHeight: CGFloat) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        self.image = image
        self.frameSize = CGSize(width: frameWidth, height: frameHeight)
    }

    func frames(for state: SpriteState) -> [CGImage] {
        if let cached = cache[state.name] { return cached }
        var result: [CGImage] = []
        for column in 0..<max(1, state.frames) {
            let rect = CGRect(
                x: CGFloat(column) * frameSize.width,
                y: CGFloat(state.row) * frameSize.height,
                width: frameSize.width,
                height: frameSize.height
            )
            if let crop = image.cropping(to: rect) {
                result.append(crop)
            }
        }
        cache[state.name] = result
        return result
    }
}

// MARK: - Toy sheet

struct ToyManifest: Decodable {
    struct ReactiveSprite: Decodable {
        let row: Int
        let frameWidth: Int
        let frames: Int
        let loop: Bool
        let notes: String?
    }

    struct Reactive: Decodable {
        let sheet: String
        let cellHeight: Int
        let groundRow: Int
        let sprites: [String: ReactiveSprite]
    }

    struct Base: Decodable {
        let sheet: String
        let frameSize: [Int]
        let framesPerToy: Int
        let groundRow: Int
        let rows: [String]
    }

    let base: Base
    let reactive: Reactive
}

final class ToySheet {
    let manifest: ToyManifest
    let baseRows: [String]

    private let baseImage: CGImage
    private let reactiveImage: CGImage
    private var baseCache: [Int: [CGImage]] = [:]
    private var reactiveCache: [String: [CGImage]] = [:]

    init(manifestURL: URL, directory: URL) throws {
        let data = try Data(contentsOf: manifestURL)
        manifest = try JSONDecoder().decode(ToyManifest.self, from: data)
        baseRows = manifest.base.rows

        guard let base = Self.loadImage(directory.appendingPathComponent(manifest.base.sheet)),
              let reactive = Self.loadImage(directory.appendingPathComponent(manifest.reactive.sheet)) else {
            throw PetError.bad("toy sheets")
        }
        baseImage = base
        reactiveImage = reactive
    }

    private static func loadImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func baseFrames(row: Int) -> [CGImage] {
        if let cached = baseCache[row] { return cached }
        let width = manifest.base.frameSize.first ?? 16
        let height = manifest.base.frameSize.count > 1 ? manifest.base.frameSize[1] : 16
        var frames: [CGImage] = []
        for column in 0..<manifest.base.framesPerToy {
            let rect = CGRect(x: column * width, y: row * height, width: width, height: height)
            if let crop = baseImage.cropping(to: rect) { frames.append(crop) }
        }
        baseCache[row] = frames
        return frames
    }

    func reactiveFrames(name: String) -> [CGImage] {
        if let cached = reactiveCache[name] { return cached }
        guard let sprite = manifest.reactive.sprites[name] else { return [] }
        var frames: [CGImage] = []
        for column in 0..<sprite.frames {
            let rect = CGRect(
                x: column * sprite.frameWidth,
                y: sprite.row * manifest.reactive.cellHeight,
                width: sprite.frameWidth,
                height: manifest.reactive.cellHeight
            )
            if let crop = reactiveImage.cropping(to: rect) { frames.append(crop) }
        }
        reactiveCache[name] = frames
        return frames
    }

    func reactiveSprite(_ name: String) -> ToyManifest.ReactiveSprite? {
        manifest.reactive.sprites[name]
    }
}

// MARK: - Animation player

final class AnimationPlayer {
    private let states: [String: SpriteState]
    private let sheet: SpriteSheet

    private(set) var pose = "idle"
    private(set) var caption = ""
    var facingLeft = false

    private var frames: [CGImage] = []
    private var index = 0
    private var elapsed: TimeInterval = 0
    private var frameDuration: TimeInterval = 0.25
    private var loops = true
    private var holdElapsed: TimeInterval = 0
    private var oneShotReturn: String?
    private var forcedDuration: TimeInterval?
    private var forcedElapsed: TimeInterval = 0
    private(set) var holdsLastFrame = false

    var currentFrame: CGImage? {
        guard !frames.isEmpty else { return nil }
        return frames[min(index, frames.count - 1)]
    }

    var isPlayingOneShot: Bool { oneShotReturn != nil }

    init(states: [String: SpriteState], sheet: SpriteSheet) {
        self.states = states
        self.sheet = sheet
        if states["idle"] != nil { _ = start("idle", caption: "") }
    }

    // Base pose request. Ignored while a one-shot is playing.
    @discardableResult
    func show(_ pose: String, caption: String) -> Bool {
        if oneShotReturn != nil { return false }
        if pose == self.pose {
            if caption != self.caption {
                self.caption = caption
                return true
            }
            return false
        }
        return start(pose, caption: caption)
    }

    // Overlay a one-shot (wave, celebrate, squish, ...) and return to `returnTo` when done.
    // Looping states (confused, offline) play for `duration` instead of their natural end.
    @discardableResult
    func playOneShot(_ pose: String, caption: String, returnTo: String, duration: TimeInterval? = nil) -> Bool {
        guard let state = states[pose] else { return false }
        holdsLastFrame = false
        oneShotReturn = returnTo
        if state.loop {
            forcedDuration = duration ?? max(1.0, Double(state.frames) / max(state.fps, 0.1))
            forcedElapsed = 0
        } else {
            forcedDuration = nil
        }
        return start(pose, caption: caption, keepOneShot: true)
    }

    @discardableResult
    private func start(_ pose: String, caption: String, keepOneShot: Bool = false) -> Bool {
        guard let state = states[pose] else { return false }
        let newFrames = sheet.frames(for: state)
        guard !newFrames.isEmpty else { return false }
        self.pose = pose
        self.caption = caption
        self.frames = newFrames
        self.index = 0
        self.elapsed = 0
        self.holdElapsed = 0
        self.frameDuration = 1.0 / max(state.fps, 0.1)
        self.loops = state.loop
        if state.loop && !keepOneShot { self.oneShotReturn = nil }
        return true
    }

    // Keeps the final frame of the current one-shot on screen (used while the
    // pet is being pressed/dragged) until releaseHold().
    func holdLastFrame() {
        holdsLastFrame = true
    }

    func releaseHold() {
        guard holdsLastFrame else { return }
        holdsLastFrame = false
        if let next = oneShotReturn {
            oneShotReturn = nil
            _ = start(next, caption: caption)
        }
    }

    // Returns true when the visible frame changed.
    @discardableResult
    func tick(_ dt: TimeInterval) -> Bool {
        guard !frames.isEmpty else { return false }

        if let forced = forcedDuration {
            forcedElapsed += dt
            if forcedElapsed >= forced {
                forcedDuration = nil
                if let next = oneShotReturn {
                    oneShotReturn = nil
                    _ = start(next, caption: caption)
                }
                return true
            }
        }

        if !loops && index >= frames.count - 1 {
            holdElapsed += dt
            if holdElapsed >= frameDuration, let next = oneShotReturn {
                if holdsLastFrame { return false }
                oneShotReturn = nil
                _ = start(next, caption: caption)
                return true
            }
            return false
        }

        elapsed += dt
        var changed = false
        while elapsed >= frameDuration {
            elapsed -= frameDuration
            if index + 1 < frames.count {
                index += 1
                changed = true
            } else if loops {
                index = 0
                changed = true
            } else {
                break
            }
        }
        return changed
    }
}

// MARK: - Music watcher

final class MusicWatcher {
    private(set) var isPlaying = false
    private var timer: Timer?
    private let queue = DispatchQueue(label: "pet.music", qos: .utility)

    func start() {
        check()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        queue.async { [weak self] in
            let playing = Self.query()
            DispatchQueue.main.async { self?.isPlaying = playing }
        }
    }

    private static func query() -> Bool {
        let script = """
        set out to ""
        if application "Music" is running then
          try
            if player state of application "Music" is playing then set out to "music"
          end try
        end if
        if out is "" and application "Spotify" is running then
          try
            if player state of application "Spotify" is playing then set out to "spotify"
          end try
        end if
        return out
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !text.isEmpty
    }
}

// MARK: - Opencode process watcher

final class OpencodeWatcher {
    private(set) var isRunning = true
    private var timer: Timer?
    private let queue = DispatchQueue(label: "pet.pgrep", qos: .utility)

    func start() {
        check()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        queue.async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            process.arguments = ["-f", "opencode"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            var running = true
            do {
                try process.run()
                process.waitUntilExit()
                running = process.terminationStatus == 0
            } catch {
                running = true
            }
            DispatchQueue.main.async { self?.isRunning = running }
        }
    }
}

// MARK: - Pet window

final class PetWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Pet view

final class PetView: NSView {
    static let scale: CGFloat = 3.5
    static let spriteRect = NSRect(x: 14, y: 28, width: 84, height: 84)

    var player: AnimationPlayer?
    weak var controller: PetController?
    var debugLines: [String] = []
    var toyFrame: CGImage?
    var toyOrigin = NSPoint(x: 98, y: 0)
    var boxBackFrame: CGImage?
    var boxFrontFrame: CGImage?
    var boxSittingOffset: CGFloat = 0
    var bobOffset: CGFloat = 0
    private var pressStartMouse = NSPoint.zero
    private var pressStartOrigin = NSPoint.zero
    private var dragged = false

    // Matches box_ref_spec.json: the box's bottom edge sits 1px below Clawd's
    // foot line, so his feet rest on the ground while the box wraps around him.
    static let boxRect = NSRect(x: 14, y: 38.5, width: 84, height: 56)

    override var isFlipped: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        Self.spriteRect.insetBy(dx: -4, dy: -4).contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            controller?.doubleClick()
            return
        }
        pressStartMouse = NSEvent.mouseLocation
        pressStartOrigin = window?.frame.origin ?? .zero
        dragged = false
        controller?.pressBegan()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let point = NSEvent.mouseLocation
        let dx = point.x - pressStartMouse.x
        let dy = point.y - pressStartMouse.y
        if !dragged, hypot(dx, dy) > 3 {
            dragged = true
            controller?.dragBegan()
        }
        guard dragged else { return }
        window.setFrameOrigin(NSPoint(x: pressStartOrigin.x + dx, y: pressStartOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        controller?.pressEnded(dragged: dragged)
        dragged = false
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.showContextMenu()
    }

    private var clawdDrawRect: NSRect {
        guard boxBackFrame != nil else {
            return Self.spriteRect.offsetBy(dx: 0, dy: bobOffset)
        }
        let top = Self.boxRect.maxY + boxSittingOffset
        return NSRect(
            x: Self.spriteRect.minX,
            y: top - Self.spriteRect.height,
            width: Self.spriteRect.width,
            height: Self.spriteRect.height
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext,
              let frame = player?.currentFrame else { return }

        context.interpolationQuality = .none
        context.setShouldAntialias(false)

        if let back = boxBackFrame {
            context.draw(back, in: Self.boxRect)
        }

        let rect = clawdDrawRect
        if player?.facingLeft == true {
            context.saveGState()
            context.translateBy(x: rect.maxX, y: 0)
            context.scaleBy(x: -1, y: 1)
            context.draw(frame, in: rect)
            context.restoreGState()
        } else {
            context.draw(frame, in: rect)
        }

        if let front = boxFrontFrame {
            context.draw(front, in: Self.boxRect)
        }

        if let toy = toyFrame {
            let ground = Self.spriteRect.minY + (24 - 20) * Self.scale
            let toyRect = NSRect(
                x: toyOrigin.x,
                y: ground + toyOrigin.y,
                width: CGFloat(toy.width) * Self.scale,
                height: CGFloat(toy.height) * Self.scale
            )
            context.draw(toy, in: toyRect)
        }

        drawCaption()
        drawDebug()
    }

    private func drawCaption() {
        guard let caption = player?.caption, !caption.isEmpty else { return }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let font = NSFont.monospacedSystemFont(ofSize: 9, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph,
        ]

        let pill = NSRect(x: 6, y: 5, width: bounds.width - 12, height: 16)
        let path = NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8)
        NSColor(calibratedWhite: 0.08, alpha: 0.78).setFill()
        path.fill()

        (caption as NSString).draw(
            in: pill.insetBy(dx: 6, dy: 2),
            withAttributes: attributes
        )
    }

    private func drawDebug() {
        guard !debugLines.isEmpty else { return }
        let panel = bounds.insetBy(dx: 3, dy: 3)
        NSColor(calibratedWhite: 0.02, alpha: 0.84).setFill()
        NSBezierPath(roundedRect: panel, xRadius: 6, yRadius: 6).fill()

        let font = NSFont.monospacedSystemFont(ofSize: 8, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(calibratedRed: 0.55, green: 1, blue: 0.7, alpha: 1),
        ]
        var y = panel.maxY - 12
        for line in debugLines {
            (line as NSString).draw(at: NSPoint(x: panel.minX + 6, y: y), withAttributes: attributes)
            y -= 10
        }
    }
}

// MARK: - HTTP server

final class PetHTTPServer {
    private let listener: NWListener
    private var connections: [ObjectIdentifier: PetHTTPConnection] = [:]

    var onState: ((String, String, Double) -> Void)?
    var poseList: (() -> [String])?

    init?(port: UInt16) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: nwPort
        )
        parameters.allowLocalEndpointReuse = true
        do {
            listener = try NWListener(using: parameters)
        } catch {
            NSLog("pet: cannot listen on 127.0.0.1:\(port): \(error)")
            return nil
        }

        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            let petConnection = PetHTTPConnection(connection: connection, server: self)
            self.connections[ObjectIdentifier(petConnection)] = petConnection
            petConnection.start()
        }
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                NSLog("pet: listener failed: \(error)")
            }
        }
        listener.start(queue: .main)
    }

    func remove(_ connection: PetHTTPConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
    }
}

final class PetHTTPConnection {
    private let connection: NWConnection
    private weak var server: PetHTTPServer?
    private var buffer = Data()
    private var finished = false

    init(connection: NWConnection, server: PetHTTPServer) {
        self.connection = connection
        self.server = server
    }

    func start() {
        connection.start(queue: .main)
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.finished else { return }
            if let data { self.buffer.append(data) }
            if self.buffer.count > 1_048_576 {
                self.respond(status: 413, reason: "Payload Too Large", json: "{\"ok\":false}")
                return
            }
            if self.buffer.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.process()
            } else if isComplete || error != nil {
                self.cleanup()
            } else {
                self.receive()
            }
        }
    }

    private func process() {
        guard let headerRange = buffer.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: buffer.subdata(in: 0..<headerRange.lowerBound), encoding: .utf8) else {
            respond(status: 400, reason: "Bad Request", json: "{\"ok\":false}")
            return
        }

        let lines = head.components(separatedBy: "\r\n")
        let requestParts = (lines.first ?? "").split(separator: " ")
        guard requestParts.count >= 2 else {
            respond(status: 400, reason: "Bad Request", json: "{\"ok\":false}")
            return
        }
        let method = String(requestParts[0]).uppercased()
        let target = String(requestParts[1])

        var contentLength = 0
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2, pair[0].lowercased() == "content-length" {
                contentLength = Int(pair[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }

        let bodyStart = headerRange.upperBound
        let available = buffer.count - bodyStart
        if available < contentLength {
            receive()
            return
        }
        let body = buffer.subdata(in: bodyStart..<(bodyStart + contentLength))
        handle(method: method, target: target, body: body)
    }

    private func handle(method: String, target: String, body: Data) {
        guard let components = URLComponents(string: "http://127.0.0.1" + target) else {
            respond(status: 400, reason: "Bad Request", json: "{\"ok\":false}")
            return
        }
        let query = components.queryItems ?? []
        func param(_ name: String) -> String? {
            query.first { $0.name == name }?.value?
                .replacingOccurrences(of: "+", with: " ")
        }

        if method == "OPTIONS" {
            respond(status: 204, reason: "No Content", json: "")
            return
        }

        switch components.path {
        case "/state":
            var pose = param("pose")
            var caption = param("cap") ?? ""
            var ttl = Double(param("ttl") ?? "") ?? 15
            if pose == nil, !body.isEmpty,
               let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                pose = json["pose"] as? String
                caption = json["cap"] as? String ?? caption
                ttl = (json["ttl"] as? Double) ?? (json["ttl"] as? Int).map(Double.init) ?? ttl
            }
            guard let finalPose = pose else {
                respond(status: 400, reason: "Bad Request", json: "{\"ok\":false,\"error\":\"missing pose\"}")
                return
            }
            let clamped = max(1, min(ttl, 600))
            let known = server?.poseList?() ?? []
            if !known.isEmpty && !known.contains(finalPose) {
                respond(status: 404, reason: "Not Found", json: "{\"ok\":false,\"error\":\"unknown pose\"}")
                return
            }
            server?.onState?(finalPose, caption, clamped)
            respond(status: 200, reason: "OK", json: jsonObject(["ok": true, "pose": finalPose]))

        case "/health":
            respond(status: 200, reason: "OK", json: jsonObject(["ok": true, "app": "Clawd"]))

        case "/poses":
            let poses = server?.poseList?() ?? []
            respond(status: 200, reason: "OK", json: jsonObject(["ok": true, "poses": poses]))

        default:
            respond(status: 404, reason: "Not Found", json: "{\"ok\":false,\"error\":\"not found\"}")
        }
    }

    private func jsonObject(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private func respond(status: Int, reason: String, json: String) {
        guard !finished else { return }
        finished = true
        let body = Data(json.utf8)
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: application/json\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: close\r\n"
        head += "Access-Control-Allow-Origin: *\r\n"
        head += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
        head += "Access-Control-Allow-Headers: *\r\n"
        head += "\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
            self?.cleanup()
        })
    }

    private func cleanup() {
        connection.cancel()
        if let server { server.remove(self) }
    }
}

// MARK: - Pet controller

private func clamp01(_ value: Double) -> Double { min(1, max(0, value)) }
private func clamp01(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }

// Slow-moving internal state that makes the pet feel alive.
struct Drives {
    var energy: Double = 0.85
    var boredom: Double = 0.15
    var curiosity: Double = 0.45
    var attention: Double = 0
    var comfort: Double = 1
}

// Fast-moving snapshot of the world the pet can perceive.
struct Percepts {
    var cursor = NSPoint.zero
    var cursorSpeed: CGFloat = 0
    var cursorDistance: CGFloat = 0
    var cursorOver = false
    var cursorParked: TimeInterval = 0
    var musicPlaying = false
    var lateNight = false
    var idle: TimeInterval = 0
}

// One intention at a time. Utility decides what wins; commitment decides how
// long it stays before it may change its mind.
enum PetAction: String, CaseIterable {
    case rest, watch, follow, pounce, wander, play, flourish, doze, sleep

    var minDuration: TimeInterval {
        switch self {
        case .rest: return 4
        case .watch: return 3
        case .follow: return 3
        case .pounce: return 0.7
        case .wander: return 5
        case .play: return 8
        case .flourish: return 3
        case .doze: return 6
        case .sleep: return 20
        }
    }

    func utility(_ drives: Drives, _ p: Percepts) -> Double {
        let sleepPressure = min(1, max(1 - drives.energy, p.idle / (p.lateNight ? 70 : 120)))
        let late = p.lateNight ? 1.5 : 1.0

        switch self {
        case .rest:
            return 0.22 + drives.boredom * 0.1 - drives.curiosity * 0.15
        case .watch:
            let near = max(0, 1 - p.cursorDistance / 420)
            return 0.1 + drives.curiosity * 0.5 + near * 0.35 + drives.attention * 0.2
        case .follow:
            let near = max(0, 1 - p.cursorDistance / 700)
            let moving = min(1, p.cursorSpeed / 600)
            return 0.05 + drives.curiosity * 0.9 + near * 0.15 + moving * 0.15 - drives.boredom * 0.2
        case .pounce:
            return (drives.curiosity > 0.75 && p.cursorSpeed > 850) ? 1.4 : 0
        case .wander:
            return 0.1 + drives.boredom * 0.9 - drives.curiosity * 0.3
        case .play:
            return 0.12 + drives.boredom * 0.9 + drives.curiosity * 0.35
        case .flourish:
            return 0.05 + drives.boredom * 0.35
        case .doze:
            return sleepPressure > 0.55 ? sleepPressure * 0.9 * late : 0
        case .sleep:
            return sleepPressure > 0.72 ? sleepPressure * 1.3 * late : 0
        }
    }
}

final class PetController {
    let states: [String: SpriteState]
    let orderedStates: [SpriteState]
    let sheet: SpriteSheet
    let player: AnimationPlayer
    let window: PetWindow
    let view: PetView

    private let music = MusicWatcher()
    private let opencode = OpencodeWatcher()
    private var timer: Timer?
    private var server: PetHTTPServer?

    private var lastTick = Date()
    private var lastMouse = NSEvent.mouseLocation
    private var lastCursorStep = NSPoint.zero
    private var mouseSpeed: CGFloat = 0
    private var idleSeconds: TimeInterval = 0
    private var overPetSince: Date?
    private var facingLeft = false

    private var drives = Drives()
    private var percepts = Percepts()
    private var action: PetAction = .rest
    private var actionSince = Date()
    private var actionPose = "idle"
    private var actionPoseUntil = Date.distantPast
    private var wanderTarget: NSPoint?
    private var isDragging = false
    private var stayUntil = Date.distantPast

    private var toy: ToySheet?
    private var toyName: String?
    private var toyFrames: [CGImage] = []
    private var toyFrameIndex = 0
    private var toyElapsed: TimeInterval = 0
    private var toyFps: Double = 6
    private var toyLoops = true
    private var toyRolls = false
    private var toyX: CGFloat = 98
    private var toyDirection: CGFloat = 1
    private var toyHopY: CGFloat = 0
    private var toyHopVelocity: CGFloat = 0
    private var nextToyHopAt = Date.distantPast
    private var nextToyAllowed = Date.distantPast
    private var toyHiddenUntil = Date.distantPast
    private var toyIsLaser = false
    private var laserTarget = NSPoint.zero
    private var nextLaserMoveAt = Date.distantPast

    private var followStartedAt = Date.distantPast
    private var followCooldownUntil = Date.distantPast
    private var blinkUntil = Date.distantPast
    private var nextBlinkAt = Date()

    private var boxSitting = false
    private var boxBackFrames: [CGImage] = []
    private var boxFrontFrames: [CGImage] = []
    private var boxFrameIndex = 0
    private var boxElapsed: TimeInterval = 0
    private let boxFps: Double = 4

    var contextMenu: NSMenu?

    private var agentPose: String?
    private var agentCaption = ""
    private var agentUntil = Date.distantPast
    private var manualPose: String?
    private var manualCaption = ""
    private var manualUntil = Date.distantPast
    private var lastStateAt = Date.distantPast
    private var lastPositionSave = Date.distantPast
    private var angryUntil = Date.distantPast
    private var pokeTimes: [Date] = []
    private var offlineUntil = Date.distantPast
    private var nextOfflineCheck = Date.distantPast

    private var behaviourPose = "idle"
    private var behaviourCaption = ""
    var behavioursEnabled = true
    var debugEnabled = false

    init() throws {
        guard let manifestURL = Assets.url("manifest.json") else { throw PetError.missing("manifest.json") }
        guard let sheetURL = Assets.url("spritesheet.png") else { throw PetError.missing("spritesheet.png") }

        let data = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)

        var mapped: [String: SpriteState] = [:]
        for (name, entry) in manifest.states {
            mapped[name] = SpriteState(
                name: name,
                row: entry.row,
                frames: entry.frames ?? manifest.framesPerState ?? 4,
                fps: entry.fps ?? 4,
                loop: entry.loop ?? true,
                category: entry.category ?? "",
                trigger: entry.trigger ?? ""
            )
        }
        guard !mapped.isEmpty else { throw PetError.bad("manifest has no states") }

        let size = manifest.frameSize ?? [24, 24]
        guard size.count >= 2,
              let sheet = SpriteSheet(url: sheetURL, frameWidth: CGFloat(size[0]), frameHeight: CGFloat(size[1])) else {
            throw PetError.bad("spritesheet.png")
        }

        self.states = mapped
        self.orderedStates = mapped.values.sorted { $0.row < $1.row }
        self.sheet = sheet
        self.player = AnimationPlayer(states: mapped, sheet: sheet)

        let rect = NSRect(x: 0, y: 0, width: 196, height: 128)
        self.window = PetWindow(
            contentRect: rect,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        self.view = PetView(frame: rect)

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.ignoresMouseEvents = true
        window.contentView = view
        view.player = player
        view.controller = self

        if let manifestURL = Assets.url("toys/toys_manifest.json"),
           let toySheet = try? ToySheet(manifestURL: manifestURL, directory: manifestURL.deletingLastPathComponent()) {
            toy = toySheet
        } else {
            NSLog("pet: toys unavailable")
        }

        music.start()
        opencode.start()
        startServer()
    }

    // MARK: lifecycle

    func start() {
        restorePosition()
        window.orderFrontRegardless()
        playLaunchWave()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func shutdown() {
        timer?.invalidate()
        savePosition()
    }

    private func startServer() {
        guard let server = PetHTTPServer(port: 47831) else { return }
        server.onState = { [weak self] pose, caption, ttl in
            self?.receive(pose: pose, caption: caption, ttl: ttl)
        }
        server.poseList = { [weak self] in self?.orderedStates.map(\.name) ?? [] }
        self.server = server
    }

    // MARK: window placement

    private func restorePosition() {
        if let saved = UserDefaults.standard.string(forKey: "PetWindowOrigin"),
           saved.split(separator: ",").count == 2 {
            let values = saved.split(separator: ",").compactMap { Double($0) }
            if values.count == 2 {
                window.setFrameOrigin(NSPoint(x: values[0], y: values[1]))
                if isOnAnyScreen(window.frame) { return }
            }
        }
        positionDefault()
    }

    private func positionDefault() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        // Put Clawd's sprite (not the whole transparent window) near the corner.
        let x = visible.maxX - 40 - PetView.spriteRect.maxX
        window.setFrameOrigin(NSPoint(x: max(visible.minX, x), y: visible.minY + 20))
    }

    func resetPosition() {
        UserDefaults.standard.removeObject(forKey: "PetWindowOrigin")
        positionDefault()
    }

    private func savePosition() {
        UserDefaults.standard.set("\(window.frame.origin.x),\(window.frame.origin.y)", forKey: "PetWindowOrigin")
    }

    private func isOnAnyScreen(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
    }

    private var spriteScreenRect: NSRect {
        let origin = window.frame.origin
        let rect = PetView.spriteRect
        return NSRect(
            x: origin.x + rect.origin.x,
            y: origin.y + rect.origin.y,
            width: rect.width,
            height: rect.height
        )
    }

    private var isLateNight: Bool {
        let hour = Calendar.current.component(.hour, from: Date())
        return hour >= 23 || hour < 6
    }

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }

    // MARK: tick

    private static let mirrorSafePoses: Set<String> = [
        "idle", "walk", "wiggle", "pounce", "sleep", "sleepy", "loaf",
        "lookaround", "bored", "wink", "shy", "happy",
    ]

    private func tick() {
        let now = Date()
        let dt = max(0, min(now.timeIntervalSince(lastTick), 0.1))
        lastTick = now

        updateMouse(dt: dt, now: now)

        if behavioursEnabled {
            updatePercepts(now: now)
            updateDrives(dt: dt, now: now)
            chooseAction(now: now)
            executeAction(now: now)
        } else {
            behaviourPose = "idle"
            behaviourCaption = ""
        }
        updateFacing()

        expireOverrides(now: now)
        let base = resolveBase(now: now)
        updateBoxAndBob(now: now, dt: dt, basePose: base.pose)
        var changed = false
        changed = player.show(base.pose, caption: base.caption) || changed
        // Mirror only poses without props/glyphs: a flipped wave or celebrate
        // tick reads wrong. Everything else (toy, box, caption) never mirrors.
        let wantFlip = facingLeft && Self.mirrorSafePoses.contains(player.pose)
        if player.facingLeft != wantFlip {
            player.facingLeft = wantFlip
            changed = true
        }
        changed = player.tick(dt) || changed
        if changed { view.needsDisplay = true }

        updateInteractivity()
        updateWalk(now: now)
        updateToy(dt: dt, now: now)
        updateOffline(now: now)
        updateDebug(now: now)
    }

    // MARK: perception

    private func updateMouse(dt: TimeInterval, now: Date) {
        let point = NSEvent.mouseLocation
        let dx = point.x - lastMouse.x
        let dy = point.y - lastMouse.y
        let distance = hypot(dx, dy)
        let instant = dt > 0 ? distance / CGFloat(dt) : 0
        mouseSpeed = mouseSpeed * 0.6 + instant * 0.4

        if distance > 2 {
            if idleSeconds > 60 {
                player.playOneShot("wave", caption: "", returnTo: resolveBase(now: now).pose)
            }
            idleSeconds = 0

            if action == .sleep || action == .doze {
                switchAction(.watch, now: now)
            }
            if mouseSpeed > 800 {
                drives.curiosity = clamp01(drives.curiosity + 0.9 * dt)
            }
            if distance > 3, mouseSpeed > 250,
               lastCursorStep.x * dx + lastCursorStep.y * dy < 0 {
                drives.curiosity = clamp01(drives.curiosity + 1.2 * dt)
            }
        }
        if distance > 0.5 {
            lastCursorStep = NSPoint(x: dx, y: dy)
        }
        lastMouse = point
    }

    private func updatePercepts(now: Date) {
        let cursor = NSEvent.mouseLocation
        percepts.cursor = cursor
        percepts.cursorSpeed = mouseSpeed
        percepts.cursorDistance = hypot(cursor.x - window.frame.midX, cursor.y - window.frame.midY)
        percepts.cursorOver = spriteScreenRect.insetBy(dx: -6, dy: -6).contains(cursor)
        if percepts.cursorOver {
            if overPetSince == nil { overPetSince = now }
        } else {
            overPetSince = nil
        }
        percepts.cursorParked = overPetSince.map { now.timeIntervalSince($0) } ?? 0
        percepts.musicPlaying = music.isPlaying
        percepts.lateNight = isLateNight
        percepts.idle = idleSeconds
    }

    // MARK: drives

    private func updateDrives(dt: TimeInterval, now: Date) {
        let resting = action == .sleep || action == .doze
        drives.energy = clamp01(drives.energy + (resting ? 0.02 : -0.005) * dt)

        let engaged = action == .follow || action == .pounce || action == .watch
            || action == .flourish || action == .play
        drives.boredom = clamp01(drives.boredom + (engaged ? -0.06 : 0.02) * dt)

        let near = max(0, 1 - percepts.cursorDistance / 500)
        if percepts.cursorSpeed > 200, near > 0.2 {
            drives.curiosity = clamp01(drives.curiosity + 0.10 * dt)
        } else {
            drives.curiosity = clamp01(drives.curiosity - 0.04 * dt)
        }
        if action == .follow {
            // Habituation: chasing the same cursor gets old after a few seconds.
            drives.curiosity = clamp01(drives.curiosity - 0.12 * dt)
            if now.timeIntervalSince(followStartedAt) > 5 {
                drives.curiosity = min(drives.curiosity, 0.12)
                followCooldownUntil = now.addingTimeInterval(8)
            }
        }

        if percepts.cursorOver {
            drives.attention = clamp01(drives.attention + 0.5 * dt)
            drives.curiosity = clamp01(drives.curiosity + 0.2 * dt)
        } else {
            drives.attention = clamp01(drives.attention - 0.15 * dt)
        }

        let stressed = percepts.cursorParked > 4 || now < angryUntil
        drives.comfort = clamp01(drives.comfort + (stressed ? -0.35 : 0.18) * dt)
    }

    // MARK: decision

    private func chooseAction(now: Date) {
        if now < stayUntil {
            if action != .rest { switchAction(.rest, now: now) }
            return
        }
        guard now.timeIntervalSince(actionSince) >= action.minDuration else { return }

        let scored = PetAction.allCases
            .filter { $0 != .play || (toy != nil && now >= nextToyAllowed && now >= agentUntil) }
            .filter { $0 != .follow || now >= followCooldownUntil }
            .map { ($0, $0.utility(drives, percepts)) }
            .sorted { $0.1 > $1.1 }
        guard let best = scored.first else { return }

        let current = action.utility(drives, percepts)
        guard best.0 != action, best.1 > current + 0.08 else { return }
        switchAction(best.0, now: now)
    }

    private func switchAction(_ next: PetAction, now: Date) {
        action = next
        actionSince = now
        actionPoseUntil = .distantPast
        wanderTarget = nil

        if next == .follow { followStartedAt = now }
        if next == .play { nextToyAllowed = now.addingTimeInterval(90) }

        boxSitting = false
        if next == .sleep, let toy, Bool.random() {
            let back = toy.reactiveFrames(name: "box_sit_back")
            let front = toy.reactiveFrames(name: "box_sit_front")
            if !back.isEmpty, !front.isEmpty {
                boxSitting = true
                boxBackFrames = back
                boxFrontFrames = front
                boxFrameIndex = 0
                boxElapsed = 0
                NSLog("pet: box sit")
            }
        }

        switch next {
        case .flourish:
            actionPose = Bool.random() ? "cool" : "wink"
        case .rest:
            actionPose = "idle"
        case .play:
            startToy()
        default:
            break
        }
        if next != .play { stopToy() }
    }

    // MARK: acting

    private func executeAction(now: Date) {
        var pose: String

        switch action {
        case .rest:
            if now >= actionPoseUntil {
                actionPose = ["idle", "lookaround", "bored", "wink"].randomElement() ?? "idle"
                actionPoseUntil = now.addingTimeInterval(5)
            }
            pose = actionPose
        case .watch:
            if now >= actionPoseUntil {
                actionPose = ["lookaround", "idle"].randomElement() ?? "lookaround"
                actionPoseUntil = now.addingTimeInterval(3)
            }
            pose = actionPose
        case .follow:
            if percepts.cursorDistance > 110 {
                pose = "walk"
            } else {
                // Caught up: paw at it, then lose interest.
                if now >= actionPoseUntil {
                    actionPose = Bool.random() ? "wiggle" : "happy"
                    actionPoseUntil = now.addingTimeInterval(0.8)
                }
                pose = actionPose
            }
        case .pounce:
            pose = "wiggle"
        case .wander:
            pose = wanderTarget != nil ? "walk" : actionPose
        case .play:
            if now >= actionPoseUntil {
                actionPose = ["lookaround", "wiggle"].randomElement() ?? "wiggle"
                actionPoseUntil = now.addingTimeInterval(1.2)
            }
            pose = toyHopY > 6 ? "happy" : actionPose
        case .flourish:
            pose = actionPose
        case .doze:
            pose = "sleepy"
        case .sleep:
            pose = "sleep"
        }

        // Reflexes override the current intention's pose without cancelling it.
        if percepts.cursorOver {
            if now < angryUntil {
                pose = "angry"
            } else if percepts.cursorParked > 5 {
                pose = "shy"
            } else {
                pose = "happy"
            }
        } else if percepts.musicPlaying {
            pose = "dance"
        }

        behaviourPose = pose
        behaviourCaption = ""
    }

    private func updateFacing() {
        if boxSitting {
            // The box is never mirrored, so neither is Clawd inside it.
            facingLeft = false
        } else if action == .play {
            facingLeft = false
        } else if action == .follow || action == .pounce {
            let dx = percepts.cursor.x - window.frame.midX
            if abs(dx) > 6 { facingLeft = dx < 0 }
        } else if action == .wander, let target = wanderTarget {
            let dx = target.x - window.frame.origin.x
            if abs(dx) > 4 { facingLeft = dx < 0 }
        } else {
            let dx = percepts.cursor.x - window.frame.midX
            if abs(dx) > 24 { facingLeft = dx < 0 }
        }
    }

    private static let busyPoses: Set<String> = [
        "thinking", "reading", "typing", "building", "browsing",
        "searching", "loading", "coffee", "flex",
    ]

    private func resolveBase(now: Date) -> (pose: String, caption: String) {
        if now < manualUntil, let manualPose {
            return (manualPose, manualCaption)
        }
        if now < agentUntil, let agentPose {
            // A blink/glance now and then so a long busy state still feels alive.
            if now >= nextBlinkAt {
                blinkUntil = now.addingTimeInterval(0.12)
                nextBlinkAt = now.addingTimeInterval(Double.random(in: 2.5...5))
            }
            if now < blinkUntil, Self.busyPoses.contains(agentPose) {
                return ("idle", agentCaption)
            }
            return (agentPose, agentCaption)
        }
        return (behaviourPose, behaviourCaption)
    }

    private func expireOverrides(now: Date) {
        if now >= manualUntil { manualPose = nil }
        if now >= agentUntil { agentPose = nil }
    }

    // MARK: movement

    private func randomWanderTarget() -> NSPoint? {
        let petCenter = NSPoint(x: window.frame.midX, y: window.frame.midY)
        guard let screen = screen(containing: petCenter) else { return nil }
        let visible = screen.visibleFrame
        let maxX = visible.maxX - window.frame.width
        let maxY = visible.maxY - window.frame.height
        guard maxX > visible.minX, maxY > visible.minY else { return nil }

        let screenCenter = NSPoint(x: visible.midX, y: visible.midY)
        let maxDistance = max(1, hypot(visible.width, visible.height) / 2)
        var best = NSPoint(x: visible.minX + 8, y: visible.minY + 8)
        var bestScore = -1.0

        for _ in 0..<16 {
            let point = NSPoint(
                x: CGFloat.random(in: visible.minX...maxX),
                y: CGFloat.random(in: visible.minY...maxY)
            )
            guard hypot(point.x - window.frame.origin.x, point.y - window.frame.origin.y) > 120 else { continue }
            let centerDistance = hypot(point.x - screenCenter.x, point.y - screenCenter.y)
            if centerDistance > bestScore {
                bestScore = centerDistance
                best = point
            }
            // Prefer spots away from the middle of the screen.
            if Double.random(in: 0...1) < min(1, centerDistance / maxDistance * 1.8) {
                return point
            }
        }
        return best
    }

    private func updateWalk(now: Date) {
        guard agentPose == nil, manualPose == nil, !isDragging,
              !percepts.cursorOver, !percepts.musicPlaying,
              !player.isPlayingOneShot else { return }

        let origin = window.frame.origin
        let center = NSPoint(x: window.frame.midX, y: window.frame.midY)
        var destination: NSPoint?
        var reference = origin
        var stop: CGFloat = 2

        switch action {
        case .follow:
            destination = percepts.cursor
            reference = center
            stop = 70
        case .wander:
            if wanderTarget == nil {
                guard now >= actionPoseUntil else { return }
                wanderTarget = randomWanderTarget()
            }
            destination = wanderTarget
            reference = origin
            stop = 2
        default:
            return
        }

        guard let target = destination else { return }
        let dx = target.x - reference.x
        let dy = target.y - reference.y
        let distance = hypot(dx, dy)

        if distance <= stop {
            if action == .wander {
                wanderTarget = nil
                actionPose = ["idle", "lookaround", "bored"].randomElement() ?? "idle"
                actionPoseUntil = now.addingTimeInterval(Double.random(in: 2...5))
            }
            return
        }

        let speed: CGFloat = distance < 40 ? max(0.9, distance / 40 * 2.8) : 2.8
        let step = min(speed, distance)
        var newOrigin = origin
        newOrigin.x += dx / distance * step
        newOrigin.y += dy / distance * step

        if let screen = screen(containing: center) {
            let visible = screen.visibleFrame
            newOrigin.x = min(max(newOrigin.x, visible.minX), visible.maxX - window.frame.width)
            newOrigin.y = min(max(newOrigin.y, visible.minY), visible.maxY - window.frame.height)
        }
        window.setFrameOrigin(newOrigin)

        if now.timeIntervalSince(lastPositionSave) > 5 {
            savePosition()
            lastPositionSave = now
        }
    }

    private func startToy() {
        guard let toy, !toy.baseRows.isEmpty else { return }
        let name = toy.baseRows.randomElement() ?? toy.baseRows[0]

        var reactive: String?
        switch name {
        case "yarn_pink", "yarn_blue": reactive = "yarn_roll"
        case "ball": reactive = "ball_roll"
        case "feather_wand": reactive = "feather_batted"
        default: break
        }

        if let reactive, let sprite = toy.reactiveSprite(reactive),
           !toy.reactiveFrames(name: reactive).isEmpty {
            toyFrames = toy.reactiveFrames(name: reactive)
            toyLoops = sprite.loop
            switch reactive {
            case "yarn_roll": toyFps = 8
            case "ball_roll": toyFps = 10
            case "feather_batted": toyFps = 8
            default: toyFps = 6
            }
        } else if let row = toy.baseRows.firstIndex(of: name) {
            toyFrames = toy.baseFrames(row: row)
            toyLoops = true
            toyFps = name == "laser_dot" ? 10 : (name == "cushion" ? 3 : 6)
        } else {
            toyFrames = []
        }

        toyFrameIndex = 0
        toyElapsed = 0
        toyName = name
        toyX = PetView.spriteRect.maxX
        toyDirection = Bool.random() ? 1 : -1
        toyHopY = 0
        toyHopVelocity = 0
        toyHiddenUntil = .distantPast
        toyIsLaser = name == "laser_dot"
        laserTarget = NSPoint(x: toyX, y: 0)
        nextLaserMoveAt = .distantPast
        nextToyHopAt = Date().addingTimeInterval(1.5)
        toyRolls = ["ball", "bell_ball", "paper_ball", "yarn_pink", "yarn_blue"].contains(name)
            || reactive == "ball_roll" || reactive == "yarn_roll"
        NSLog("pet: toy \(name) frames=\(toyFrames.count)")
    }

    private func stopToy() {
        toyFrames = []
        toyName = nil
        toyHopY = 0
        toyHopVelocity = 0
        view.toyFrame = nil
    }

    private func updateToy(dt: TimeInterval, now: Date) {
        guard action == .play, !toyFrames.isEmpty,
              now >= agentUntil, now >= manualUntil else {
            if view.toyFrame != nil { view.toyFrame = nil }
            return
        }

        toyElapsed += dt
        let duration = 1.0 / toyFps
        var changed = false
        while toyElapsed >= duration {
            toyElapsed -= duration
            if toyFrameIndex + 1 < toyFrames.count {
                toyFrameIndex += 1
                changed = true
            } else if toyLoops {
                toyFrameIndex = 0
                changed = true
            } else {
                break
            }
        }
        let frame = toyFrames[toyFrameIndex]
        let width = CGFloat(frame.width) * PetView.scale
        let maxX = max(PetView.spriteRect.maxX, view.bounds.width - width - 6)

        if toyIsLaser {
            // The dot darts around, even across Clawd - it's just light.
            if now >= nextLaserMoveAt {
                laserTarget = NSPoint(
                    x: CGFloat.random(in: 40...max(41, view.bounds.width - width - 20)),
                    y: CGFloat.random(in: 0...30)
                )
                nextLaserMoveAt = now.addingTimeInterval(Double.random(in: 0.4...1.2))
            }
            let dx = laserTarget.x - toyX
            let dy = laserTarget.y - toyHopY
            let distance = hypot(dx, dy)
            if distance > 1 {
                let speed = min(6.0, distance)
                toyX += dx / distance * speed
                toyHopY += dy / distance * speed
                changed = true
            }
        } else if toyRolls {
            toyX += toyDirection * 1.1
            if toyX <= PetView.spriteRect.maxX {
                toyX = PetView.spriteRect.maxX
                toyDirection = 1
            }
            if toyX >= maxX {
                toyX = maxX
                toyDirection = -1
            }
            changed = true
        } else {
            toyX = PetView.spriteRect.maxX
        }

        if !toyIsLaser {
            if toyHopY == 0, actionPose == "wiggle", now >= nextToyHopAt {
                toyHopVelocity = 3.0
                nextToyHopAt = now.addingTimeInterval(Double.random(in: 0.8...1.6))
            }
            if toyHopY > 0 || toyHopVelocity > 0 {
                let wasAirborne = toyHopY > 0
                toyHopVelocity -= 0.2
                toyHopY = max(0, toyHopY + toyHopVelocity)
                if toyHopY == 0 { toyHopVelocity = 0 }
                if wasAirborne, toyHopY == 0 {
                    // Caught under the paw: vanish for a beat, then reappear elsewhere.
                    toyHiddenUntil = now.addingTimeInterval(0.5)
                    toyX = Bool.random() ? PetView.spriteRect.maxX : maxX
                }
                changed = true
            }
        }

        view.toyFrame = now < toyHiddenUntil ? nil : frame
        view.toyOrigin = NSPoint(x: toyX, y: toyHopY)
        if changed { view.needsDisplay = true }
    }

    private func updateBoxAndBob(now: Date, dt: TimeInterval, basePose: String) {
        if boxSitting, basePose == "sleep" {
            boxElapsed += dt
            let duration = 1.0 / boxFps
            var changed = false
            while boxElapsed >= duration {
                boxElapsed -= duration
                if !boxBackFrames.isEmpty {
                    boxFrameIndex = (boxFrameIndex + 1) % boxBackFrames.count
                    changed = true
                }
            }
            let index = min(boxFrameIndex, max(0, boxBackFrames.count - 1))
            view.boxBackFrame = boxBackFrames.isEmpty ? nil : boxBackFrames[index]
            view.boxFrontFrame = boxFrontFrames.isEmpty ? nil : boxFrontFrames[min(index, boxFrontFrames.count - 1)]
            view.boxSittingOffset = 5 * PetView.scale
            view.bobOffset = 0
            if changed { view.needsDisplay = true }
        } else {
            view.boxBackFrame = nil
            view.boxFrontFrame = nil
            let calm = ["idle", "sleep", "sleepy", "loaf", "bored", "wink"].contains(basePose)
            let bob = calm ? (sin(now.timeIntervalSinceReferenceDate * 2 * .pi * 0.35) * 1.2).rounded() : 0
            if bob != view.bobOffset {
                view.bobOffset = bob
                view.needsDisplay = true
            }
        }
    }

    private func updateInteractivity() {
        let over = spriteScreenRect.contains(NSEvent.mouseLocation)
        if window.ignoresMouseEvents == over {
            window.ignoresMouseEvents = !over
        }
    }

    private func updateOffline(now: Date) {
        guard !opencode.isRunning, now.timeIntervalSince(lastStateAt) > 30 else { return }
        if now < offlineUntil { return }
        guard now >= nextOfflineCheck else { return }
        offlineUntil = now.addingTimeInterval(10)
        nextOfflineCheck = now.addingTimeInterval(60)
        player.playOneShot("offline", caption: "opencode offline", returnTo: resolveBase(now: now).pose, duration: 10)
    }

    private func updateDebug(now: Date) {
        guard debugEnabled else {
            if !view.debugLines.isEmpty { view.debugLines = [] }
            return
        }
        view.debugLines = [
            "action \(action.rawValue) \(String(format: "%.1fs", now.timeIntervalSince(actionSince)))",
            String(format: "cur %.2f  bor %.2f", drives.curiosity, drives.boredom),
            String(format: "ene %.2f  att %.2f", drives.energy, drives.attention),
            String(format: "com %.2f  idle %.0fs", drives.comfort, idleSeconds),
            String(format: "spd %.0f  dist %.0f", Double(mouseSpeed), Double(percepts.cursorDistance)),
            "toy \(toyName ?? "-") \(toyFrames.isEmpty ? "" : "\(toyFrameIndex + 1)/\(toyFrames.count)")",
        ]
    }

    // MARK: agent input

    private func receive(pose: String, caption: String, ttl: Double) {
        let now = Date()
        NSLog("pet: state pose=\(pose) ttl=\(Int(ttl)) cap=\(caption)")
        lastStateAt = now
        idleSeconds = 0
        nextBlinkAt = now.addingTimeInterval(1.5)

        guard let state = states[pose] else {
            NSLog("pet: unknown pose '\(pose)'")
            player.playOneShot("confused", caption: "", returnTo: resolveBase(now: now).pose, duration: 2.5)
            return
        }

        if state.loop {
            agentPose = pose
            agentCaption = caption
            agentUntil = now.addingTimeInterval(ttl)
        } else {
            let fallback = fallbackPose(for: pose)
            agentPose = fallback
            agentCaption = caption
            agentUntil = now.addingTimeInterval(ttl)
            player.playOneShot(pose, caption: caption, returnTo: fallback)
        }
    }

    private func fallbackPose(for pose: String) -> String {
        switch pose {
        case "wave", "celebrate", "squish", "love": return "idle"
        case "surprised": return "thinking"
        default: return "idle"
        }
    }

    // MARK: user input

    func pressBegan() {
        let now = Date()
        idleSeconds = 0
        drives.attention = clamp01(drives.attention + 0.2)
        player.playOneShot("squish", caption: "", returnTo: resolveBase(now: now).pose)
        player.holdLastFrame()
    }

    func dragBegan() {
        isDragging = true
        wanderTarget = nil
        switchAction(.rest, now: Date())
    }

    func pressEnded(dragged: Bool) {
        let now = Date()
        player.releaseHold()
        isDragging = false

        if dragged {
            // Resettle briefly where it was put, then wander again.
            stayUntil = now.addingTimeInterval(2)
            switchAction(.rest, now: now)
        } else {
            pokeTimes = pokeTimes.filter { now.timeIntervalSince($0) < 8 }
            pokeTimes.append(now)
            drives.curiosity = clamp01(drives.curiosity + 0.2)
            drives.boredom = clamp01(drives.boredom - 0.2)
            if pokeTimes.count >= 5 {
                angryUntil = now.addingTimeInterval(5)
            }
        }
        savePosition()
    }

    func doubleClick() {
        let now = Date()
        idleSeconds = 0
        drives.attention = clamp01(drives.attention + 0.4)
        player.playOneShot("love", caption: "", returnTo: resolveBase(now: now).pose)
    }

    func setManual(pose: String) {
        let now = Date()
        guard let state = states[pose] else { return }
        if state.loop {
            manualPose = pose
            manualCaption = "test: \(pose)"
            manualUntil = now.addingTimeInterval(10)
        } else {
            manualPose = nil
            player.playOneShot(pose, caption: "test: \(pose)", returnTo: "idle")
        }
        idleSeconds = 0
    }

    func playLaunchWave() {
        player.playOneShot("wave", caption: "", returnTo: "idle")
    }

    func forcePlay() {
        let now = Date()
        manualPose = nil
        manualUntil = .distantPast
        agentPose = nil
        agentUntil = .distantPast
        switchAction(.play, now: now)
    }

    func showContextMenu() {
        guard let menu = contextMenu else { return }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        menu.popUp(positioning: nil, at: point, in: view)
    }

    func thumbnail(for pose: String) -> NSImage? {
        guard let state = states[pose], let frame = sheet.frames(for: state).first else { return nil }
        return NSImage(cgImage: frame, size: NSSize(width: 16, height: 16))
    }

    var statusIcon: NSImage? {
        guard let idle = states["idle"], let frame = sheet.frames(for: idle).first else { return nil }
        return NSImage(cgImage: frame, size: NSSize(width: 18, height: 18))
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: PetController?
    private var statusItem: NSStatusItem?
    private var behavioursEnabled = true
    private var debugEnabled = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            controller = try PetController()
        } catch {
            NSLog("pet: failed to start: \(error)")
            NSApp.terminate(nil)
            return
        }
        setupStatusItem()
        controller?.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.shutdown()
    }

    private func setupStatusItem() {
        guard let controller else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = controller.statusIcon
            button.toolTip = "Clawd"
        }

        let menu = NSMenu()

        let testItem = NSMenuItem(title: "Test pose", action: nil, keyEquivalent: "")
        let testMenu = NSMenu(title: "Test pose")
        for state in controller.orderedStates {
            let entry = NSMenuItem(title: state.name, action: #selector(testPose(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = state.name
            entry.toolTip = state.trigger
            entry.image = controller.thumbnail(for: state.name)
            testMenu.addItem(entry)
        }
        testItem.submenu = testMenu
        menu.addItem(testItem)

        let playToy = NSMenuItem(title: "Play with toy", action: #selector(playWithToy(_:)), keyEquivalent: "")
        playToy.target = self
        menu.addItem(playToy)

        let behaviours = NSMenuItem(title: "Behaviours", action: #selector(toggleBehaviours(_:)), keyEquivalent: "")
        behaviours.target = self
        behaviours.state = .on
        menu.addItem(behaviours)

        let debug = NSMenuItem(title: "Debug overlay", action: #selector(toggleDebug(_:)), keyEquivalent: "d")
        debug.target = self
        menu.addItem(debug)

        menu.addItem(.separator())

        let reset = NSMenuItem(title: "Reset position", action: #selector(resetPosition(_:)), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)

        let quit = NSMenuItem(title: "Quit Clawd", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
        controller.contextMenu = menu
    }

    @objc private func testPose(_ sender: NSMenuItem) {
        guard let pose = sender.representedObject as? String else { return }
        controller?.setManual(pose: pose)
    }

    @objc private func playWithToy(_ sender: NSMenuItem) {
        controller?.forcePlay()
    }

    @objc private func toggleBehaviours(_ sender: NSMenuItem) {
        behavioursEnabled.toggle()
        sender.state = behavioursEnabled ? .on : .off
        controller?.behavioursEnabled = behavioursEnabled
    }

    @objc private func toggleDebug(_ sender: NSMenuItem) {
        debugEnabled.toggle()
        sender.state = debugEnabled ? .on : .off
        controller?.debugEnabled = debugEnabled
    }

    @objc private func resetPosition(_ sender: NSMenuItem) {
        controller?.resetPosition()
    }

    @objc private func quit(_ sender: NSMenuItem) {
        NSApp.terminate(nil)
    }
}

// MARK: - Main

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
