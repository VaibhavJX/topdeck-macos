import AppKit
import Darwin

enum AgentProvider: String, CaseIterable, Identifiable {
    case codex = "Codex"
    case claude = "Claude Code"
    var id: String { rawValue }
    var settings: String { self == .codex ? ".codex/hooks.json" : ".claude/settings.local.json" }
}

struct AgentEvent: Codable, Identifiable, Equatable {
    let id: UUID
    let provider: String
    let name: String
    let project: String
    let tool: String
    let input: String
    let created: Date

    var isApproval: Bool { name == "PermissionRequest" }
}

struct AgentBridge {
    static let approvalLifetime: TimeInterval = 86

    let directory: URL
    var heartbeat: URL { directory.appendingPathComponent("heartbeat") }

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Topdeck/Agent Bridge", isDirectory: true)
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    func beat() throws {
        if !FileManager.default.fileExists(atPath: directory.path) { try prepare() }
        try Data(String(ProcessInfo.processInfo.processIdentifier).utf8).write(to: heartbeat, options: .atomic)
    }

    func isOnline(now: Date = .now) -> Bool {
        guard let values = try? heartbeat.resourceValues(forKeys: [.contentModificationDateKey]),
              let modified = values.contentModificationDate,
              now.timeIntervalSince(modified) < 5 else { return false }
        return true
    }

    func eventURL(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".event") }
    func replyURL(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".reply") }

    func receive(_ event: AgentEvent) throws {
        try JSONEncoder().encode(event).write(to: eventURL(event.id), options: .atomic)
    }

    func respond(to event: AgentEvent, allow: Bool) throws {
        guard event.isApproval, Date.now.timeIntervalSince(event.created) < Self.approvalLifetime,
              FileManager.default.fileExists(atPath: eventURL(event.id).path)
        else { throw CocoaError(.fileNoSuchFile) }
        try Data((allow ? "allow" : "deny").utf8).write(to: replyURL(event.id), options: .atomic)
    }

    func events() -> [AgentEvent] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return [] }
        return items.compactMap { url in
            guard url.pathExtension == "event" || url.pathExtension == "reply" else { return nil }
            if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let modified = values.contentModificationDate,
               Date.now.timeIntervalSince(modified) > Self.approvalLifetime + 30 {
                try? fm.removeItem(at: url)
                return nil
            }
            guard url.pathExtension == "event", let data = try? Data(contentsOf: url),
                  let event = try? JSONDecoder().decode(AgentEvent.self, from: data),
                  url.lastPathComponent == eventURL(event.id).lastPathComponent,
                  !event.isApproval || Date.now.timeIntervalSince(event.created) < Self.approvalLifetime
            else { return nil }
            if event.isApproval && fm.fileExists(atPath: replyURL(event.id).path) { return nil }
            return event
        }.sorted { $0.created < $1.created }
    }

    func processHook(provider: String, payload: Data) -> Data? {
        guard isOnline(), payload.count <= 128_000,
              let value = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let eventName = value["hook_event_name"] as? String,
              ["PermissionRequest", "SessionStart", "UserPromptSubmit", "Stop"].contains(eventName) else { return nil }

        var input = ""
        if eventName == "PermissionRequest" {
            guard let arguments = value["tool_input"],
                  let encoded = try? JSONSerialization.data(withJSONObject: arguments,
                                                            options: [.fragmentsAllowed, .prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
                  encoded.count <= 28_000 else { return nil }
            input = String(decoding: encoded, as: UTF8.self)
        }
        let event = AgentEvent(id: UUID(), provider: provider, name: eventName,
                               project: value["cwd"] as? String ?? "",
                               tool: value["tool_name"] as? String ?? "", input: input, created: .now)
        do { try receive(event) } catch { return nil }
        guard event.isApproval else { return nil }

        let fm = FileManager.default
        defer {
            try? fm.removeItem(at: eventURL(event.id))
            try? fm.removeItem(at: replyURL(event.id))
        }
        while Date.now.timeIntervalSince(event.created) < Self.approvalLifetime && isOnline() {
            if let reply = try? String(contentsOf: replyURL(event.id), encoding: .utf8),
               reply == "allow" || reply == "deny" {
                var decision = ["behavior": reply]
                if reply == "deny" { decision["message"] = "Declined in Topdeck." }
                return try? JSONSerialization.data(withJSONObject: [
                    "hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision] as [String: Any]
                ])
            }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return nil
    }

    func configuration(for provider: AgentProvider, root: URL, executable: String, add: Bool) throws {
        let url = root.appendingPathComponent(provider.settings)
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: url.path)
        if !exists && !add { return }
        var json: [String: Any] = [:]
        if exists {
            guard let value = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
            else { throw CocoaError(.fileReadCorruptFile) }
            json = value
        }
        guard json["hooks"] == nil || json["hooks"] is [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        var hooks = json["hooks"] as? [String: Any] ?? [:]
        let path = "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let command = path + " --topdeck-agent-hook " + (provider == .codex ? "codex" : "claude")
        for event in ["PermissionRequest", "SessionStart", "UserPromptSubmit", "Stop"] {
            guard hooks[event] == nil || hooks[event] is [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
            var groups = hooks[event] as? [[String: Any]] ?? []
            for index in groups.indices.reversed() {
                guard let handlers = groups[index]["hooks"] as? [[String: Any]] else { continue }
                let retained = handlers.filter { handler in
                    let command = handler["command"] as? String ?? ""
                    return !command.contains("/Topdeck.app/Contents/MacOS/Topdeck' --topdeck-agent-hook ")
                }
                if retained.count == handlers.count { continue }
                if retained.isEmpty { groups.remove(at: index) }
                else { groups[index]["hooks"] = retained }
            }
            if add {
                let handler: [String: Any] = ["type": "command", "command": command,
                                              "timeout": event == "PermissionRequest" ? 90 : 3]
                groups.append(["hooks": [handler]])
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        json["hooks"] = hooks.isEmpty ? nil : hooks
        let encoded = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (encoded + Data("\n".utf8)).write(to: url, options: .atomic)
    }
}

final class Agents: ObservableObject {
    @Published private(set) var pending: [AgentEvent] = []
    @Published private(set) var recent: [AgentEvent] = []
    @Published private(set) var status = ""
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "agentBridgeEnabled")
            if enabled { refresh() }
            else {
                try? FileManager.default.removeItem(at: bridge.heartbeat)
                lastHeartbeat = .distantPast
                pending = []
                recent = []
            }
        }
    }
    private let bridge = AgentBridge()
    private var lastHeartbeat = Date.distantPast
    var onApproval: (() -> Void)?
    var onActivity: ((String) -> Void)?

    init() { enabled = UserDefaults.standard.bool(forKey: "agentBridgeEnabled") }

    func refresh() {
        guard enabled else { return }
        if Date.now.timeIntervalSince(lastHeartbeat) >= 1.5 {
            do {
                try bridge.beat()
                lastHeartbeat = .now
            } catch {
                status = error.localizedDescription
                return
            }
        }
        let events = bridge.events()
        let requests = events.filter(\.isApproval)
        if requests != pending {
            let hasNew = requests.contains { request in !pending.contains(where: { $0.id == request.id }) }
            pending = requests
            if hasNew { onApproval?() }
        }
        let notifications = events.filter { !$0.isApproval }
        if !notifications.isEmpty {
            recent = Array((notifications.reversed() + recent).prefix(20))
            for event in notifications {
                try? FileManager.default.removeItem(at: bridge.eventURL(event.id))
                onActivity?(eventLabel(event))
            }
        }
    }

    func eventLabel(_ event: AgentEvent) -> String {
        let action: String
        switch event.name {
        case "SessionStart": action = "session started"
        case "UserPromptSubmit": action = "working"
        case "Stop": action = "finished a turn"
        default: action = "needs a decision"
        }
        return "\(event.provider) \(action)"
    }

    func respond(_ event: AgentEvent, allow: Bool) {
        do {
            try bridge.respond(to: event, allow: allow)
            onActivity?(allow ? "Agent request approved" : "Agent request declined")
        } catch {
            status = "That request is no longer available."
        }
        pending.removeAll { $0.id == event.id }
    }

    func configure(_ provider: AgentProvider, add: Bool) {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.title = add ? "Connect \(provider.rawValue) project" : "Disconnect \(provider.rawValue) project"
        panel.message = "Choose the project containing \(provider.settings)."
        panel.prompt = add ? "Connect Project" : "Disconnect Project"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let root = panel.url, let executable = Bundle.main.executablePath else { return }
        do {
            try bridge.configuration(for: provider, root: root, executable: executable, add: add)
            status = add ? "Connected \(root.lastPathComponent). Restart the agent session."
                         : "Removed Topdeck hooks from \(root.lastPathComponent)."
            if add { enabled = true }
        } catch {
            status = "Couldn’t update \(provider.settings). \(error.localizedDescription)"
        }
    }
}
