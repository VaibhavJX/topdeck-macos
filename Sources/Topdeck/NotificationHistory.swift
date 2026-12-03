import AppKit
import Darwin
import SQLite3
import SwiftUI

struct SystemNotice: Identifiable, Equatable, Sendable {
    let id: String
    let source: String
    let date: Date
    let title: String
    let subtitle: String
    let message: String

    func matches(source filter: String, query: String) -> Bool {
        guard filter.isEmpty || filter == source else { return false }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || [source, title, subtitle, message].contains { $0.localizedStandardContains(term) }
    }
}

enum NoticeReaderError: Error, Equatable {
    case denied, missing, busy, unsupported, unreadable

    var message: String {
        switch self {
        case .denied: return "Allow Topdeck in System Settings → Privacy & Security → Full Disk Access, then reopen Topdeck."
        case .missing: return "The Notification Center database was not found on this Mac."
        case .busy: return "Notification Center is updating. Try refreshing in a moment."
        case .unsupported: return "This Notification Center database format is unsupported."
        case .unreadable: return "Couldn’t read the Notification Center database."
        }
    }
}

// This on-disk format is private to macOS. A changed schema is reported in the UI.
// Verified schema references: piro0919/nonja (Tahoe) and ydkhatri/mac_apt, plugins/notifications.py.
enum NoticeReader {
    static func databaseURL() throws -> URL {
        if #available(macOS 15, *) {
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
        }
        let length = confstr(_CS_DARWIN_USER_DIR, nil, 0)
        guard length > 1 else { throw NoticeReaderError.missing }
        var path = [CChar](repeating: 0, count: length)
        guard confstr(_CS_DARWIN_USER_DIR, &path, path.count) == length else { throw NoticeReaderError.missing }
        return URL(fileURLWithPath: String(cString: path)).appendingPathComponent("com.apple.notificationcenter/db2/db")
    }

    static func recent(at url: URL) throws -> [SystemNotice] {
        var db: OpaquePointer?
        let code = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        defer { sqlite3_close(db) }
        guard code == SQLITE_OK, let db else { throw failure(code, db: db) }
        sqlite3_busy_timeout(db, 300)
        let query = """
            SELECT hex(r.uuid), a.identifier, r.delivered_date, r.data
            FROM record AS r LEFT JOIN app AS a ON r.app_id = a.app_id
            WHERE r.delivered_date IS NOT NULL
            ORDER BY r.delivered_date DESC LIMIT 100
            """
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, query, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK, let statement else { throw failure(prepared, db: db) }

        var notices: [SystemNotice] = []
        var ids = Set<String>()
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return notices }
            guard step == SQLITE_ROW else { throw failure(step, db: db) }
            let seconds = sqlite3_column_double(statement, 2)
            let id = sqlite3_column_text(statement, 0).map { String(cString: $0) } ?? ""
            guard seconds.isFinite, !id.isEmpty, ids.insert(id).inserted else { continue }
            var payload: [String: Any] = [:]
            let length = Int(sqlite3_column_bytes(statement, 3))
            if length > 0, length <= 4_000_000, let bytes = sqlite3_column_blob(statement, 3) {
                let data = Data(bytes: bytes, count: length)
                payload = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
            }
            let source = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? payload["app"] as? String ?? ""
            let fields = payload["req"] as? [String: Any] ?? [:]
            notices.append(SystemNotice(id: id, source: source, date: Date(timeIntervalSinceReferenceDate: seconds),
                                        title: text(fields["titl"]), subtitle: text(fields["subt"]),
                                        message: text(fields["body"])))
        }
    }

    private static func text(_ value: Any?) -> String {
        if let text = value as? String { return text }
        // Some apps supply a format, a resolved localized string, and arguments.
        guard let localized = value as? [Any] else { return "" }
        if localized.count > 1, let resolved = localized[1] as? String, !resolved.isEmpty { return resolved }
        return localized.first as? String ?? ""
    }

    private static func failure(_ code: Int32, db: OpaquePointer?) -> NoticeReaderError {
        let cause = db.map(sqlite3_system_errno)
        if cause == EACCES || cause == EPERM || code == SQLITE_PERM || code == SQLITE_AUTH { return .denied }
        if cause == ENOENT || cause == ENOTDIR { return .missing }
        switch code {
        case SQLITE_BUSY, SQLITE_LOCKED: return .busy
        case SQLITE_ERROR, SQLITE_SCHEMA, SQLITE_NOTADB: return .unsupported
        default: return .unreadable
        }
    }
}

struct NotificationHistoryPage: View {
    @AppStorage("notificationHistoryEnabled") private var enabled = false
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @State private var notices: [SystemNotice] = []
    @State private var appNames: [String: String] = [:]
    @State private var source = ""
    @State private var query = ""
    @State private var refreshID = UUID()
    @State private var loading = false
    @State private var error: NoticeReaderError?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Show other apps’ notifications", isOn: $enabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                Spacer()
                if enabled {
                    Button { refreshID = UUID() } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Refresh notification history").help("Refresh")
                        .disabled(loading)
                }
            }
            if !enabled {
                Text("Enable to read recent Notification Center items on this Mac. Topdeck needs Full Disk Access.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if loading {
                ProgressView("Reading notifications…").controlSize(.small)
            } else if let error {
                Text(error.message).font(.callout).foregroundStyle(.secondary)
                if error == .denied {
                    Button("Open Full Disk Access Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            } else if notices.isEmpty {
                Label("No recent notifications", systemImage: "bell").foregroundStyle(.secondary)
            } else {
                HStack {
                    TextField("Search recent notifications", text: $query)
                    Picker("Source", selection: $source) {
                        Text("All apps").tag("")
                        ForEach(appNames.keys.sorted { displayName($0) < displayName($1) }, id: \.self) { id in
                            Text(displayName(id)).tag(id)
                        }
                    }.labelsHidden().fixedSize()
                }
                let filtered = notices.filter { $0.matches(source: source, query: query) }
                if filtered.isEmpty { Text("No matching notifications.").font(.callout).foregroundStyle(.secondary) }
                ForEach(filtered) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(displayName(entry.source)).font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                            Spacer()
                            Text(entry.date, format: .dateTime.month().day().hour().minute())
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        if !entry.title.isEmpty { Text(entry.title).font(.callout.weight(.semibold)) }
                        if !entry.subtitle.isEmpty { Text(entry.subtitle).font(.caption.weight(.medium)) }
                        if !entry.message.isEmpty { Text(entry.message).font(.callout).textSelection(.enabled) }
                        if entry.title.isEmpty && entry.subtitle.isEmpty && entry.message.isEmpty {
                            Text("Preview unavailable").font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(9).deckCardSurface()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: enabled ? refreshID.uuidString : "disabled") {
            guard enabled else {
                notices = []
                appNames = [:]
                error = nil
                source = ""
                query = ""
                loading = false
                return
            }
            loading = true
            error = nil
            do {
                let entries = try await Task.detached(priority: .utility) {
                    try NoticeReader.recent(at: NoticeReader.databaseURL())
                }.value
                guard !Task.isCancelled else { return }
                var names: [String: String] = [:]
                for id in Set(entries.map(\.source)) where !id.isEmpty {
                    let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                    names[id] = app?.deletingPathExtension().lastPathComponent ?? id
                }
                notices = entries
                appNames = names
                if !source.isEmpty && names[source] == nil { source = "" }
            } catch {
                guard !Task.isCancelled else { return }
                notices = []
                appNames = [:]
                self.error = error as? NoticeReaderError ?? .unreadable
            }
            loading = false
        }
    }

    private func displayName(_ bundleID: String) -> String {
        appNames[bundleID] ?? (bundleID.isEmpty ? "Unknown app" : bundleID)
    }
}
