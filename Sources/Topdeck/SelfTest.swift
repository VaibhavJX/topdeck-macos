import AppKit
import SQLite3

private struct TestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw TestFailure(message: message) }
}

@MainActor
func runSelfTest() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("topdeck-test-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let builtIn = CGRect(x: -1470, y: 150, width: 1470, height: 956)
    let left = CGRect(x: -1470, y: 1074, width: 645, height: 32)
    let right = CGRect(x: -645, y: 1074, width: 645, height: 32)
    let layout = NotchLayout(screen: builtIn, inset: 32, left: left, right: right)
    let compact = layout.frame(expanded: false)
    let expanded = layout.frame(expanded: true)
    try check(layout.cameraWidth == 180 && compact.midX == -735, "Notch is off the camera center")
    try check(compact.maxY == builtIn.maxY && expanded.maxY == builtIn.maxY, "Notch lost the top edge")
    try check(compact.height == 34 && expanded.height > compact.height, "Notch expansion failed")
    let external = NotchLayout(screen: CGRect(x: 10, y: -900, width: 1600, height: 900),
                               inset: 0, left: nil, right: nil)
    try check(external.frame(expanded: false).midX == 810 && external.frame(expanded: false).maxY == 0,
              "External display fallback placement failed")
    print("PASS camera alignment and external display placement")

    let domain = "local.topdeck.test.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: domain) else { throw TestFailure(message: "Couldn’t start test preferences") }
    defer { defaults.removePersistentDomain(forName: domain) }
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    let desk = Desk(defaults: defaults, pasteboard: pasteboard)

    let file = root.appendingPathComponent("test note.txt")
    try Data("test".utf8).write(to: file)
    let added = desk.addFiles([file, file, root.appendingPathComponent("missing")])
    try check(added == 1, "File shelf did not reject a duplicate and missing file")
    let restored = Desk(defaults: defaults, pasteboard: pasteboard)
    try check(restored.shelf.map(\.url) == [file], "File shelf did not persist")
    desk.removeFile(desk.shelf[0])
    try check(desk.shelf.isEmpty && fm.fileExists(atPath: file.path), "Removing a file reference changed the original")
    print("PASS file shelf add, deduplicate, persist and remove")

    pasteboard.clearContents()
    pasteboard.setString("First item", forType: .string)
    desk.pollClipboard()
    try check(desk.clipboard.first?.title == "First item", "Clipboard did not capture text")
    let first = desk.clipboard[0]
    let privateItem = NSPasteboardItem()
    privateItem.setString("Private fixture", forType: .string)
    privateItem.setString("", forType: .init("org.nspasteboard.ConcealedType"))
    pasteboard.clearContents()
    pasteboard.writeObjects([privateItem])
    desk.pollClipboard()
    try check(desk.clipboard.count == 1, "Concealed clipboard data was captured")
    desk.restore(first)
    try check(pasteboard.string(forType: .string) == "First item", "Clipboard restore did not write text")
    pasteboard.clearContents()
    pasteboard.writeObjects([file as NSURL])
    desk.pollClipboard()
    try check(desk.clipboard.first?.title == file.lastPathComponent, "Clipboard did not capture file URLs")
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    guard let image = bitmap?.representation(using: .png, properties: [:]) else {
        throw TestFailure(message: "Couldn’t create the clipboard image fixture")
    }
    pasteboard.clearContents()
    pasteboard.setData(image, forType: .png)
    desk.pollClipboard()
    try check(desk.clipboard.first?.title == "Image", "Clipboard did not capture a PNG")
    desk.restore(desk.clipboard[0])
    try check(pasteboard.data(forType: .png) == image, "Clipboard restore did not write the original image")
    desk.trackClipboard = false
    try check(desk.clipboard.isEmpty, "Clipboard disable did not clear history")
    print("PASS clipboard text, file, image, restore and concealed-item filtering")

    desk.addTask("  Something to do ")
    try check(desk.tasks.first?.title == "Something to do", "Task did not save")
    desk.toggleTask(desk.tasks[0])
    let tasks = Desk(defaults: defaults, pasteboard: pasteboard)
    try check(tasks.tasks.first?.done == true, "Task completion did not persist")
    desk.removeTask(desk.tasks[0])
    try check(desk.tasks.isEmpty, "Task did not delete")
    let today = Today(defaults: defaults)
    today.startTimer(minutes: 5)
    try check((today.timerEnd?.timeIntervalSinceNow ?? 0) > 295, "Focus timer start failed")
    today.cancelTimer()
    try check(today.timerEnd == nil, "Focus timer did not cancel")
    print("PASS tasks and focus timer")

    let tabs = NotchTabs(defaults: defaults)
    tabs.add(.notes)
    tabs.add(.notes)
    tabs.move(.notes, by: -1)
    tabs.remove(.today)
    try check(tabs.visible == [.today, .media, .shelf, .voice, .notes, .agents], "Tab order changed unexpectedly")
    tabs.remove(.voice)
    try check(NotchTabs(defaults: defaults).visible == tabs.visible, "Tab choices did not persist")
    let notesFolder = root.appendingPathComponent("Notes")
    let notes = NotesStore(directory: notesFolder)
    let note = notes.create()
    notes.set(\.title, to: "Mock interview", for: note)
    notes.set(\.body, to: "Bring a portfolio", for: note)
    let reloaded = NotesStore(directory: notesFolder)
    try check(reloaded.search("PORTFOLIO").map(\.id) == [note] && reloaded.search("unrelated").isEmpty,
              "Notes did not save or search by body")
    try reloaded.delete(note)
    try check(NotesStore(directory: notesFolder).notes.isEmpty, "Deleted note returned")
    let lyrics = TimedLyric.parse("[00:12.5][00:18.00]Chorus\n[00:01.20]Start")
    try check(lyrics.map(\.time) == [1.2, 12.5, 18] && lyrics.last?.text == "Chorus", "Timed lyrics out of order")
    try check(Today.symbol(forWeatherCode: 0) != Today.symbol(forWeatherCode: 95), "Weather icons are identical")
    let design = InterviewSession.practiceSteps(for: "How would you design a library catalog?")
    let experience = InterviewSession.practiceSteps(for: "Tell me about a time you helped a teammate.")
    try check(design.count == 3 && experience.count == 3 && design != experience, "Interview outlines did not match the question")
    print("PASS tab customization, local notes, weather symbols, and synced lyrics")
    print("PASS offline interview practice outlines")
    try checkNotificationHistory(in: root)

    let bridge = AgentBridge(directory: root.appendingPathComponent("bridge"))
    let payload = Data("""
    {"hook_event_name":"PermissionRequest","cwd":"/test","tool_name":"Bash","tool_input":{"command":"echo test"}}
    """.utf8)
    let offline = bridge.processHook(provider: "Codex", payload: payload)
    try check(offline == nil, "The hook did not fall back while unavailable")
    try bridge.beat()
    let activity = Data("""
    {"hook_event_name":"Stop","cwd":"/test"}
    """.utf8)
    _ = bridge.processHook(provider: "Codex", payload: activity)
    try check(bridge.events().first?.name == "Stop", "Agent lifecycle event did not arrive")

    for provider in AgentProvider.allCases {
        let settings = root.appendingPathComponent(provider.settings)
        try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("""
        {"custom":1,"hooks":{"PermissionRequest":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo existing"}]}]}}
        """.utf8).write(to: settings)
        let app = "/Applications/My Apps/Topdeck.app/Contents/MacOS/Topdeck"
        try bridge.configuration(for: provider, root: root, executable: app, add: true)
        try bridge.configuration(for: provider, root: root, executable: app, add: true)
        let connected = try String(contentsOf: settings, encoding: .utf8)
        try check(connected.components(separatedBy: "--topdeck-agent-hook").count == 5,
                  "\(provider.rawValue) hook installation is not idempotent")
        try bridge.configuration(for: provider, root: root, executable: app, add: false)
        let disconnected = try String(contentsOf: settings, encoding: .utf8)
        try check(!disconnected.contains("--topdeck-agent-hook") && disconnected.contains("echo existing")
                  && disconnected.contains("\"custom\""), "\(provider.rawValue) hook removal changed existing settings")
    }

    for allow in [true, false] {
        let queue = DispatchQueue(label: "local.topdeck.test.hook")
        let result = DispatchGroup()
        let replyFile = root.appendingPathComponent(allow ? "allowed" : "denied")
        result.enter()
        queue.async {
            defer { result.leave() }
            if let reply = bridge.processHook(provider: "Codex", payload: payload) {
                try? reply.write(to: replyFile)
            }
        }
        var request: AgentEvent?
        for _ in 0..<40 {
            request = bridge.events().first(where: \.isApproval)
            if request != nil { break }
            Thread.sleep(forTimeInterval: 0.025)
        }
        guard let request else { throw TestFailure(message: "Approval request never arrived") }
        try check(request.input.contains("echo test"), "Approval did not show the proposed command")
        try bridge.respond(to: request, allow: allow)
        try check(result.wait(timeout: .now() + 2) == .success, "Approval reply did not finish")
        let reply = try String(contentsOf: replyFile, encoding: .utf8)
        try check(reply.contains(allow ? "\"allow\"" : "\"deny\""), "Approval returned an incorrect decision")
    }
    print("PASS Codex and Claude Code hook setup, activity, allow, deny and fallback")
}

private func checkNotificationHistory(in root: URL) throws {
    let url = root.appendingPathComponent("notices.sqlite")
    var db: OpaquePointer?
    try check(sqlite3_open(url.path, &db) == SQLITE_OK, "Couldn’t create the notification fixture")
    defer { sqlite3_close(db) }
    let payload = try PropertyListSerialization.data(fromPropertyList: [
        "req": ["titl": "Meeting", "subt": ["key", "Calendar"], "body": "Starts soon"]
    ], format: .binary, options: 0)
    let blob = payload.map { String(format: "%02x", $0) }.joined()
    let sql = """
        CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT);
        CREATE TABLE record (uuid BLOB, app_id INTEGER, delivered_date REAL, data BLOB);
        INSERT INTO app VALUES (1, 'fixture.calendar');
        INSERT INTO record VALUES (x'16', 1, 50, x'\(blob)');
        INSERT INTO record VALUES (x'12', 1, 60, x'0102');
        """
    try check(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "Couldn’t populate the notification fixture")
    let notices = try NoticeReader.recent(at: url)
    try check(notices.map(\.id) == ["12", "16"] && notices.last?.subtitle == "Calendar",
              "Notification sorting or payload decoding failed")
    try check(notices.filter { $0.matches(source: "fixture.calendar", query: "soon") }.count == 1 &&
              notices.filter { $0.matches(source: "other", query: "") }.isEmpty,
              "Notification source or text filtering failed")
    print("PASS read-only notification history, sorting, malformed records and filtering")
}
