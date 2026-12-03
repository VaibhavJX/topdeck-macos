import AppKit
import Carbon
import ServiceManagement
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case today = "Home", shelf = "Files", clipboard = "Clipboard", media = "Media",
         voice = "Voice", agents = "Agents", calendar = "Calendar", weather = "Weather",
         reminders = "Reminders", focus = "Focus", notes = "Notes", notifications = "Notifications",
         interview = "Interview", activity = "Activity", chat = "Chat", dictations = "Murmure", prompter = "Prompter", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .today: return "square.grid.2x2"
        case .chat: return "bubble.left.and.bubble.right"
        case .dictations: return "water.waves"
        case .prompter: return "text.rectangle"
        case .calendar: return "calendar"
        case .weather: return "cloud.sun"
        case .reminders: return "checklist"
        case .focus: return "timer"
        case .notes: return "note.text"
        case .shelf: return "tray"
        case .clipboard: return "list.clipboard"
        case .media: return "play.square"
        case .voice: return "waveform"
        case .agents: return "terminal"
        case .notifications: return "bell"
        case .interview: return "person.2.wave.2"
        case .activity: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        }
    }
}

class TopEdgePanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class DeckPanel: TopEdgePanel {
    var onInteraction: (() -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .keyDown { onInteraction?() }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if event.keyCode == kVK_ANSI_J && modifiers == [.control, .option] {
            if !event.isARepeat { onEscape?() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class Topdeck: NSObject, NSApplicationDelegate, ObservableObject {
    let studio = Studio.shared
    let tabs = NotchTabs()
    let history = DictationHistory()
    let prompter = Prompter()
    let effects = EffectsController()
    let sounds = DeskSounds()
    let release = ReleaseCheck()
    lazy var arrivals = ArrivalWatcher { [weak self] kind, url in
        guard let self, self.studio.options.externalPreviews else { return }
        if self.studio.options.screenshotCard { _ = self.desk.addFiles([url]) }
        self.feedback(kind == .airDrop ? .delivery(url) : .screenshot(url))
    }
    @Published var editingHome = false { didSet { if oldValue != editingHome {placePanels()} } }
    @Published var editingTabs = false { didSet { if oldValue != editingTabs {placePanels()} } }
    @Published var preferencesPage = PreferencesPage.general
    @Published var positioning = false
    @Published var chatStatus = ""
    var capturingShortcut = false
    var preferencesWindow:NSWindow?
    var positioningWindow:NSPanel?
    var activeScreenID:String?
    var islandSavedExpansion = false
    var localKeyMonitor:Any?
    var pendingModifier:DispatchWorkItem?
    var modifierHeld=false, modifierStarted=false, handsFree=false, previousCaps=false
    var lastBattery:Int?
    let desk = Desk()
    let media = Media()
    let dictation = Dictation()
    let agents = Agents()
    let today = Today()
    let assistant = Assistant()
    @Published var page = Page.today {
        didSet {
            guard oldValue != page else { return }
            if page != .today { editingHome = false }
            if page != .prompter { prompter.pause() }
            if UserDefaults.standard.bool(forKey: "diagnostics.localCounts") {
                var counts = UserDefaults.standard.dictionary(forKey: "diagnostics.counts") as? [String: Int] ?? [:]
                counts[page.rawValue, default: 0] += 1
                UserDefaults.standard.set(counts, forKey: "diagnostics.counts")
            }
            if expanded { placePanels() }
        }
    }
    @Published var expanded = false
    @Published private(set) var notch = NotchLayout()
    private var hoverTimer: DispatchWorkItem?
    private var hoverPreview = false
    @Published var dockVisible: Bool {
        didSet { UserDefaults.standard.set(dockVisible, forKey: "dockVisible"); placePanels() }
    }
    @Published var capturing = false
    @Published var loginStatus = ""
    @Published var hotkeyStatus = ""
    @Published private(set) var monitorsKeys = false

    private var deck: DeckPanel!
    private var badge: NSPanel!
    private var statusItem: NSStatusItem!
    private var quickTimer: Timer?
    private var deviceTimer: Timer?
    private var keyMonitor: Any?
    private var hotkeys: [EventHotKeyRef] = []
    private var hotkeyHandler: EventHandlerRef?
    private var screenshot: Process?

    override init() {
        dockVisible = UserDefaults.standard.object(forKey: "dockVisible") as? Bool ?? true
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupPanels()
        setupMenu()
        setupHotkeys()
        connectStudio()
        refreshKeyMonitor()
        desk.refreshPower()
        media.refreshAudio()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        today.onTimerDone = { [weak self] in self?.desk.announce("Timer finished", "timer") }
        media.onTrackChange = { [weak self] title in self?.desk.announce(title, "music.note") }
        agents.onActivity = { [weak self] title in
            guard let self else{return}
            let cue:Cue = title.contains("finished") ? .finish : (title.contains("approved") || title.contains("declined") ? .answer : .start)
            self.sounds.cue(cue,options:self.studio.options)
            if self.studio.options.agentAlerts && !self.studio.options.meeting { self.desk.announce(title,"terminal");self.feedback(.agent(cue)) }
        }
        agents.onApproval = { [weak self] in
            guard let self else{return}
            self.sounds.cue(.request,options:self.studio.options)
            if self.studio.options.agentAlerts && !self.studio.options.meeting {
                self.desk.announce("Agent approval requested","terminal");self.feedback(.agent(.request))
                if self.studio.options.showAgentPanel {self.show(.agents,key:false)}
            }
        }
        quickTimer = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.desk.pollClipboard()
                self?.agents.refresh()
                if let self, self.hoverPreview, !self.deck.frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) {
                    self.hide()
                }
            }
        }
        deviceTimer = Timer(timeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.media.refreshIfConnected()
                self?.media.refreshAudio()
                self?.desk.refreshPower()
                self?.refreshStudioSignals()
            }
        }
        if let quickTimer { RunLoop.main.add(quickTimer, forMode: .common) }
        if let deviceTimer { RunLoop.main.add(deviceTimer, forMode: .common) }
        let firstLaunch = !UserDefaults.standard.bool(forKey: "launched")
        if firstLaunch { UserDefaults.standard.set(true, forKey: "launched"); show(.today) }
        else { placePanels() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        quickTimer?.invalidate()
        deviceTimer?.invalidate()
        arrivals.configure(enabled:false)
        SystemSpectrum.shared.setEnabled(false)
        effects.stop()
        pendingModifier?.cancel()
        if let localKeyMonitor {NSEvent.removeMonitor(localKeyMonitor)}
        screenshot?.terminate()
        dictation.cancel()
        assistant.clear()
        if agents.enabled { try? FileManager.default.removeItem(at: AgentBridge().heartbeat) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        for ref in hotkeys { UnregisterEventHotKey(ref) }
        if let hotkeyHandler { RemoveEventHandler(hotkeyHandler) }
    }

    private func setupPanels() {
        let deck = DeckPanel(contentRect: NSRect(x: 0, y: 0, width: 688, height: 455),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.deck = deck
        configure(deck)
        deck.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        deck.onInteraction = { [weak self] in self?.hoverPreview = false }
        deck.becomesKeyOnlyIfNeeded = false
        deck.onEscape = { [weak self] in self?.hide() }
        deck.contentView = NSHostingView(rootView: DeckView(app: self, desk: desk, dictation: dictation,
                                                          media: media, agents: agents, today: today, assistant: assistant, tabs: tabs, studio: studio))
        let badge = TopEdgePanel(contentRect: NSRect(x: 0, y: 0, width: 270, height: 44),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.badge = badge
        configure(badge)
        badge.level = deck.level
        badge.contentView = NSHostingView(rootView: BadgeView(app: self, desk: desk, dictation: dictation, agents: agents,
                                                                     today: today, media: media))
    }

    private func configure(_ panel: NSPanel) {
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
    }

    private func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled",
                                           accessibilityDescription: "Topdeck")
        let menu = NSMenu()
        addMenuItem("Open Topdeck", action: #selector(toggle), key: "j", to: menu)
        menu.addItem(.separator())
        addMenuItem("Add Files…", action: #selector(pickFiles), key: "", to: menu)
        addMenuItem("Capture Screenshot…", action: #selector(capture), key: "", to: menu)
        addMenuItem("Start or Stop Dictation", action: #selector(toggleDictation), key: "", to: menu)
        addMenuItem("Settings", action: #selector(showSettings), key: ",", to: menu)
        menu.addItem(.separator())
        addMenuItem("Quit Topdeck", action: #selector(quit), key: "q", to: menu)
        statusItem.menu = menu
    }

    private func addMenuItem(_ title: String, action: Selector, key: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc func toggle() { expanded ? hide() : show() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func showSettings() { openPreferences(.general) }
    @objc private func screenChanged() { placePanels() }

    func show(_ target: Page? = nil, key: Bool = true) {
        hoverPreview = false
        hoverTimer?.cancel()
        if target == .settings {openPreferences(.general);return}
        if let target { page = target }
        if studio.options.placement == .auto {activeScreenID=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}).map(screenID)}
        expanded = true
        placePanels()
        if key { deck.makeKeyAndOrderFront(nil) }
    }

    func previewNotch(_ inside: Bool) {
        hoverTimer?.cancel()
        guard inside, !expanded else { return }
        let timer = DispatchWorkItem { [weak self] in
            guard let self, !self.expanded, self.badge.isVisible, self.badge.frame.contains(NSEvent.mouseLocation) else { return }
            self.show(.today, key: false)
            self.hoverPreview = true
        }
        hoverTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: timer)
    }

    func hide() {
        hoverTimer?.cancel()
        hoverPreview = false
        prompter.pause()
        expanded = false
        placePanels()
    }

    func placePanels() {
        guard let deck, let badge, !capturing, !positioning, let screen=displayForNotch() else{return}
        let options=studio.options
        var layout = NotchLayout(screen:screen.frame,inset:screen.safeAreaInsets.top,left:screen.auxiliaryTopLeftArea,right:screen.auxiliaryTopRightArea)
        let floating=options.placement == .island || (options.placement == .auto && screen.safeAreaInsets.top == 0)
        layout.panelWidth=min(890,screen.frame.width-8)
        let wide=layout.panelWidth>=650
        let maxHeight=max(150,screen.frame.height-layout.stripHeight-30)
        let homeHeight:CGFloat=wide ? 172 : 290
        let editorHeight:CGFloat=editingHome ? 216 : 0
        let barHeight:CGFloat=editingTabs ? 36 : 0
        layout.bodyHeight=min(maxHeight,(page == .today ? homeHeight+editorHeight : 345)+barHeight)
        if floating { layout.configureIsland(in:screen.frame,at:options.islandPositions[screenID(screen)]) }
        if notch != layout { notch = layout }
        deck.setFrame(layout.frame(expanded: true), display: true)
        badge.setFrame(layout.frame(expanded: false), display: true)
        if expanded { badge.orderOut(nil); deck.orderFrontRegardless() }
        else {
            if deck.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && dockVisible {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
                    guard let self, !self.expanded else { return }
                    self.deck.orderOut(nil)
                }
            } else {
                deck.orderOut(nil)
            }
            if dockVisible { badge.orderFrontRegardless() }
            else { badge.orderOut(nil) }
        }
    }

    @objc func pickFiles() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.title = "Add files to Topdeck"
        panel.prompt = "Add to Shelf"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK else { return }
        _ = desk.addFiles(panel.urls)
        show(.shelf)
    }

    func drop(_ urls: [URL]) -> Bool {
        guard desk.addFiles(urls) > 0 else { return false }
        show(.shelf, key: false)
        return true
    }

    @objc func capture() {
        guard !capturing else { return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            desk.announce("Allow Screen Recording for Topdeck and try again", "exclamationmark.circle")
            return
        }
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/Topdeck", isDirectory: true)
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { desk.announce("Couldn’t create the screenshot folder", "exclamationmark.circle"); return }
        let stamp = Date.now.formatted(.iso8601).replacingOccurrences(of: ":", with: "-")
        let file = directory.appendingPathComponent("Capture \(stamp) \(UUID().uuidString.prefix(5)).png")

        capturing = true
        expanded = false
        deck.orderOut(nil)
        badge.orderOut(nil)
        let process = Process()
        screenshot = process
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", file.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.capturing = false
                self.screenshot = nil
                if result.terminationStatus == 0, self.desk.addFiles([file]) > 0 {
                    self.show(.shelf, key: false)
                    self.feedback(.screenshot(file))
                } else {
                    self.placePanels()
                    if result.terminationStatus != 0 && !CGPreflightScreenCaptureAccess() {
                        self.desk.announce("Check Screen Recording access", "exclamationmark.circle")
                    }
                }
            }
        }
        do { try process.run() }
        catch {
            capturing = false
            screenshot = nil
            placePanels()
            desk.announce("Couldn’t start screenshot capture", "exclamationmark.circle")
        }
    }

    @objc func toggleDictation() {
        if !dictation.recording { show(.voice, key: false) }
        dictation.toggle()
    }

    private func setupHotkeys() {
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr, id.signature == 0x5444504B else { return OSStatus(eventNotHandledErr) }
            let app = Unmanaged<Topdeck>.fromOpaque(context).takeUnretainedValue()
            let action = id.id
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            DispatchQueue.main.async { app.handleHotkey(action, pressed: pressed) }
            return noErr
        }, types.count, &types, pointer, &hotkeyHandler)
        guard status == noErr else { hotkeyStatus = "Global shortcuts couldn’t start."; return }

        let modifiers = UInt32(controlKey | optionKey)
        let registrations: [(Int, Int, String)] = [(kVK_ANSI_J, 1, "⌃⌥J"), (kVK_ANSI_D, 2, "⌃⌥D"),
                                                   (kVK_ANSI_4, 3, "⌃⌥4")]
        var unavailable: [String] = []
        for (key, action, label) in registrations {
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(UInt32(key), modifiers, EventHotKeyID(signature: 0x5444504B, id: UInt32(action)),
                                             GetApplicationEventTarget(), 0, &ref)
            if result == noErr, let ref { hotkeys.append(ref) }
            else { unavailable.append(label) }
        }
        if !unavailable.isEmpty { hotkeyStatus = "Shortcut unavailable: " + unavailable.joined(separator: ", ") }
    }

    private func handleHotkey(_ action: UInt32, pressed: Bool) {
        switch (action, pressed) {
        case (1, true): toggle()
        case (2, true):
            guard studio.options.dictationEnabled, studio.options.modifierShortcut == "Control + Option + D" else{return}
            if !dictation.recording && !dictation.preparing && !dictation.insertInField { show(.voice, key: false) }
            dictation.shortcutPressed()
        case (2, false): dictation.shortcutReleased()
        case (3, true): capture()
        default: break
        }
    }

    func refreshKeyMonitor(requestAccess: Bool = false) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        monitorsKeys = false
        pendingModifier?.cancel();modifierHeld=false;modifierStarted=false;handsFree=false
        if let localKeyMonitor {NSEvent.removeMonitor(localKeyMonitor);self.localKeyMonitor=nil}
        let options=studio.options
        guard desk.shortcutFeedback || desk.keyboardSounds || options.caseLights || options.deviceTicks || options.modifierShortcut != "Control + Option + D" else{return}
        localKeyMonitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp,.flagsChanged,.systemDefined]) { [weak self] event in
            MainActor.assumeIsolated {self?.feedback(for:event)};return event
        }
        let allowed = requestAccess ? CGRequestListenEventAccess() : CGPreflightListenEventAccess()
        guard allowed else { return }
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown,.keyUp,.flagsChanged,.systemDefined]) { [weak self] event in
            MainActor.assumeIsolated { self?.feedback(for: event) }
        }
        monitorsKeys = keyMonitor != nil
    }

    private func feedback(for event: NSEvent) {
        if handleStudioKey(event) {return}
        guard event.type == .keyDown else{return}
        guard desk.shortcutFeedback, event.modifierFlags.contains(.command),
              !event.modifierFlags.contains(.control) else { return }
        let action: (String, String)?
        switch Int(event.keyCode) {
        case kVK_ANSI_C: action = ("Copy", "document.on.document")
        case kVK_ANSI_V: action = ("Paste", "clipboard")
        case kVK_ANSI_X: action = ("Cut", "scissors")
        case kVK_ANSI_Z where event.modifierFlags.contains(.shift): action = ("Redo", "arrow.uturn.forward")
        case kVK_ANSI_Z: action = ("Undo", "arrow.uturn.backward")
        case kVK_ANSI_S: action = ("Save", "arrow.down.document")
        default: action = nil
        }
        if let (label, icon) = action, !studio.options.meeting { desk.announce(label + " shortcut", icon); feedback(.key(label)) }
    }

    func setLogin(_ enable: Bool) {
        do {
            if enable { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginStatus = SMAppService.mainApp.status == .requiresApproval ? "Approve Topdeck in Login Items." : ""
        } catch { loginStatus = error.localizedDescription }
        objectWillChange.send()
    }
}
