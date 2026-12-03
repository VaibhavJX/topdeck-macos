import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BadgeView: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var desk: Desk
    @ObservedObject var dictation: Dictation
    @ObservedObject var agents: Agents
    @ObservedObject var today: Today
    @ObservedObject var media: Media
    @State private var dropping = false

    var body: some View {
        ZStack {
            NotchStrip(app: app, desk: desk, dictation: dictation, agents: agents, media: media, today: today, dropping: dropping)
                .background(.black, in: NotchShape(floating: app.notch.floating))
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                Button { app.show(.today) } label: {
                    Color.clear.contentShape(Rectangle())
                }.accessibilityLabel("Open Topdeck").help("Open Home")
                Button { app.show(compactDestination) } label: {
                    Color.clear.contentShape(Rectangle())
                        .frame(width: max(44, (app.notch.compactWidth - app.notch.cameraWidth) / 2))
                }.accessibilityLabel("Open " + compactDestination.rawValue).help("Open " + compactDestination.rawValue)
            }
        }
        .frame(width: app.notch.compactWidth, height: app.notch.stripHeight)
        .buttonStyle(.plain)
        .contentShape(NotchShape(floating: app.notch.floating))
        .onHover { inside in if !dropping { app.previewNotch(inside) } }
        .onChange(of: dropping) { _, active in if active { app.previewNotch(false) } }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { loadFiles($0, into: app) }
    }

    private var compactDestination: Page {
        if dictation.recording { return .voice }
        if !agents.pending.isEmpty { return .agents }
        if media.playing { return .media }
        if today.timerEnd != nil { return .focus }
        return .media
    }
}

struct DeckView: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var desk: Desk
    @ObservedObject var dictation: Dictation
    @ObservedObject var media: Media
    @ObservedObject var agents: Agents
    @ObservedObject var today: Today
    @ObservedObject var assistant: Assistant
    @State private var dropping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reminderText = ""
    @ObservedObject var tabs: NotchTabs
    @ObservedObject var studio: Studio
    @State private var editingTab = Page.today
    @StateObject private var interview = InterviewSession()
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @State private var voicePage = 0
    @State private var question = ""
    @State private var requestToApprove: AgentEvent?

    private var tint: Color { theme.accent }

    var body: some View {
        VStack(spacing: 0) {
            Button { app.hide() } label: {
                NotchStrip(app: app, desk: desk, dictation: dictation, agents: agents, media: media, today: today)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Collapse notch")
            .keyboardShortcut(.escape, modifiers: [])
            VStack(alignment: .leading, spacing: 0) {
                if app.editingTabs { tabEditor }
                navigationBar
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, app.page == .today ? 8 : 12)
                        .padding(.bottom, 10)
                }
                .id(app.page)
            }
            .background { panelBackground }
            .frame(height: app.notch.bodyHeight)
            .padding(.horizontal, app.notch.floating ? 0 : 12)
        }
        .frame(width: app.notch.panelWidth, height: app.notch.stripHeight + app.notch.bodyHeight)
        .background(.black)
        .mask(alignment: .top) {
            NotchShape(bottomRadius: app.expanded ? 24 : 15, floating: app.notch.floating)
                .frame(width: app.expanded ? app.notch.panelWidth : app.notch.compactWidth,
                       height: app.notch.stripHeight + (app.expanded ? app.notch.bodyHeight : 0))
                .animation(studio.options.entrance == "Fade" ? nil : entranceAnimation, value: app.expanded)
        }
        .opacity(studio.options.entrance == "Fade" && !app.expanded ? 0 : 1)
        .animation(studio.options.entrance == "Fade" ? entranceAnimation : nil, value: app.expanded)
        .environment(\.colorScheme, .dark)
        .environment(\.locale, studio.options.locale == "System" ? .current : Locale(identifier:studio.options.locale))
        .tint(tint)
        .onDrop(of: [.fileURL], isTargeted: $dropping) { loadFiles($0, into: app) }
        .overlay {
            if dropping && app.page != .shelf {
                Label("Add to file shelf", systemImage: "tray.and.arrow.down.fill")
                    .font(.headline).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: app.expanded) { _, expanded in if !expanded { interview.stop(); app.prompter.pause() } }
        .onChange(of: app.page) { _, page in if page != .interview { interview.stop() } }
        .confirmationDialog("Allow this tool request?", isPresented: Binding(
            get: { requestToApprove != nil },
            set: { if !$0 { requestToApprove = nil } }
        ), titleVisibility: .visible, presenting: requestToApprove) { event in
            Button("Approve once") { agents.respond(event, allow: true); requestToApprove = nil }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var entranceAnimation: Animation? {
        if reduceMotion || studio.options.entrance == "Instant" { return nil }
        if studio.options.entrance == "Spring" { return .spring(duration: 0.28, bounce: 0.18) }
        return .easeOut(duration: 0.2)
    }

    @ViewBuilder private var panelBackground: some View {
        if app.page == .today {
            let style = studio.options.home.backdrop
            ZStack {
                if style == .dynamic { theme.panelBackdrop } else { SceneSurface(style: style) }
                if (style == .album || style == .dynamic && media.playing), let url = media.artworkURL {
                    GeometryReader { proxy in
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill().frame(width: proxy.size.width, height: proxy.size.height)
                                .clipped().blur(radius: 22).opacity(style == .album ? 0.88 : 0.45)
                        } placeholder: { Color.clear }
                    }.clipped()
                }
                if style != .dynamic { Color.black.opacity(0.36) }
            }.allowsHitTesting(false)
        } else { theme.panelBackdrop }
    }

    private var tabEditor: some View {
        HStack(spacing: 10) {
            Text("Edit the tab bar").font(.caption.weight(.semibold))
            Spacer()
            Button { tabs.move(editingTab, by: -1) } label: { Image(systemName: "chevron.left") }
                .disabled(tabs.visible.first == editingTab).accessibilityLabel("Move selected tab left")
            Button { tabs.move(editingTab, by: 1) } label: { Image(systemName: "chevron.right") }
                .disabled(tabs.visible.last == editingTab).accessibilityLabel("Move selected tab right")
            Button("Store") { app.openPreferences(.store) }
            Text("\(tabs.visible.count)/9").font(.caption.monospacedDigit())
            Button("Done") { app.editingTabs = false }.accessibilityLabel("Finish editing tabs")
        }.controlSize(.small).padding(.horizontal, 16).frame(height: 34)
        .onAppear { editingTab = tabs.visible.contains(app.page) ? app.page : tabs.visible.first ?? .today }
        .onChange(of: tabs.visible) { _, pages in if !pages.contains(editingTab) { editingTab = pages.first ?? .today } }
    }

    private var navigationBar: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(Array(tabs.visible.enumerated()), id: \.element) { index, page in
                            let selected = app.editingTabs ? editingTab == page : app.page == page
                            Button { if app.editingTabs { editingTab = page } else { app.show(page) } } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: page.icon)
                                        .symbolVariant(selected ? .fill : .none)
                                        .frame(width: 16)
                                    if selected {
                                        Text(page.rawValue).lineLimit(1)
                                    }
                                    if page == .clipboard && !desk.clipboard.isEmpty {
                                        Text(String(desk.clipboard.count)).font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 4).background(.white.opacity(0.16), in: Capsule())
                                    }
                                }
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 9)
                                .frame(height: 27)
                                .foregroundStyle(selected ? tint : Color.white.opacity(0.73))
                                .background(selected ? tint.opacity(0.15) : .clear, in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(page.rawValue)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .help(page.rawValue)
                            .id(page)
                            .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command) : nil)
                        }
                    }
                }
                .onChange(of: app.page) { _, page in proxy.scrollTo(page, anchor: .center) }
            }
            if desk.awake { Image(systemName: "cup.and.saucer.fill").foregroundStyle(tint).help("Keep awake is on") }
            Menu {
                Button("Edit Home") { app.beginHomeEditor() }
                Button("Edit the tab bar") { app.editBar() }
                Button("Tab Store…") { app.openPreferences(.store) }
                Divider()
                ForEach(Page.allCases.filter { $0 != .settings }) { page in
                    Button { app.show(page) } label: { Label(page.rawValue, systemImage: page.icon) }
                }
                Divider()
                Button("Add files…") { app.pickFiles() }
                Button("Capture screenshot…") { app.capture() }
                Divider()
                Button("Appearance…") { app.openPreferences(.appearance) }
                Button("Settings…") { app.openPreferences(.general) }
                Button("Quit Topdeck") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold))
                    .frame(width: 28, height: 26)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("All pages and settings").help("All pages and settings")
        }
        .padding(.horizontal, 15)
        .frame(height: 34)
        .background(.black.opacity(0.35))
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    }

    @ViewBuilder private var content: some View {
        switch app.page {
        case .today: HomePage(app: app, media: media, today: today, agents: agents, studio: studio)
        case .chat: chatContent
        case .dictations: DictationsPage(app: app, history: app.history, dictation: dictation)
        case .prompter: PrompterPage(model: app.prompter)
        case .calendar: CalendarPage(today: today)
        case .weather: WeatherPage(today: today)
        case .focus: FocusPage(today: today, desk: desk)
        case .reminders: reminderContent
        case .notes: NotesPage()
        case .shelf: FilesPage(app: app, desk: desk)
        case .clipboard: ClipboardPage(desk: desk)
        case .media: mediaContent
        case .voice: voiceContent
        case .agents: agentContent
        case .notifications: card { NotificationHistoryPage() }
        case .interview: InterviewPage(session: interview)
        case .activity: activityContent
        case .settings: Button("Open Settings…") { app.openPreferences(.general) }
        }
    }

    private var reminderContent: some View {
        card {
            title("Apple Reminders", "checklist")
            if !today.reminderStatus.isEmpty {
                note(today.reminderStatus)
                if today.reminderStatus != "No open reminders." {
                    Button("Connect Reminders") { today.connectReminders() }
                }
            }
            HStack {
                TextField("New reminder", text: $reminderText).onSubmit(addReminder)
                Button("Add", action: addReminder).disabled(reminderText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ForEach(today.reminders, id: \.calendarItemIdentifier) { item in
                Button { today.complete(item) } label: {
                    Label(item.title ?? "Untitled reminder", systemImage: "circle")
                }.buttonStyle(.plain)
            }
        }
    }

    private func addReminder() {
        if today.addReminder(reminderText) { reminderText = "" }
    }

    private var mediaContent: some View {
        let columns = app.notch.panelWidth >= 650
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        return VStack(alignment: .leading, spacing: 10) {
            columns {
                card {
                    HStack(spacing: 10) {
                        MediaArtwork(media: media).frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(media.track.isEmpty ? "Now playing" : media.track)
                                .font(.headline).lineLimit(2)
                            if !media.artist.isEmpty {
                                Text(media.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Picker("Player", selection: $media.player) {
                                ForEach(Media.Player.allCases) { Text($0.rawValue).tag($0) }
                            }.labelsHidden().controlSize(.small).fixedSize()
                        }
                        Spacer(minLength: 2)
                    }
                    MediaTransport(media: media)
                    if !media.message.isEmpty { note(media.message) }
                    HStack {
                        Button("Open") { media.openPlayer() }
                        Button("Connect") { media.run(.refresh) }
                        if media.busy { ProgressView().controlSize(.small) }
                    }
                }
                card { MediaLyricsView(media: media) }
            }
            card {
                title("Sound output", "speaker.wave.2")
                if media.outputs.isEmpty {
                    note("No audio outputs detected.")
                } else {
                    Picker("Output", selection: Binding(get: { media.selectedOutput }, set: media.selectOutput)) {
                        ForEach(media.outputs) { Text($0.name).tag($0.id) }
                    }
                }
                if let current = media.volume {
                    Slider(value: Binding(get: { current }, set: media.setVolume), in: 0...1) {
                        Text("Volume")
                    }
                } else {
                    note("This output doesn’t expose software volume.")
                }
                Button("Sound Settings") { openSettings("com.apple.Sound-Settings.extension") }
                Button("Display Settings") { openSettings("com.apple.Displays-Settings.extension") }
            }
        }
    }

    private var voiceContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Voice mode", selection: $voicePage) {
                Text("Dictation").tag(0)
                Text("Assistant").tag(1)
            }.pickerStyle(.segmented).labelsHidden()
            if voicePage == 0 {
                card {
                    HStack {
                        Picker("Language", selection: $dictation.language) {
                            ForEach(Dictation.languages, id: \.self) { code in
                                Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                            }
                        }.disabled(dictation.recording || dictation.preparing)
                        Spacer()
                        Button(dictation.recording ? "Stop" : "Record") { dictation.toggle() }
                            .buttonStyle(.borderedProminent).disabled(dictation.preparing)
                    }
                    note(dictation.status)
                    TextEditor(text: $dictation.text).font(.callout).frame(minHeight: 86)
                        .accessibilityLabel("Dictation transcript")
                        .disabled(dictation.recording || dictation.preparing)
                    HStack {
                        Button("Copy text") { desk.copyText(dictation.text) }.disabled(dictation.text.isEmpty || dictation.recording)
                        Button("Ask assistant") { question = dictation.text; voicePage = 1 }
                            .disabled(dictation.text.isEmpty || dictation.recording)
                    }
                }
            } else {
                card {
                    if let availability = assistant.availability { note(availability) }
                    HStack {
                        TextField("Ask about anything", text: $question).onSubmit(ask)
                        Button("Ask", action: ask).buttonStyle(.borderedProminent)
                            .disabled(question.isEmpty || !assistant.pending.isEmpty || assistant.availability != nil)
                    }
                    Toggle("Read replies aloud", isOn: $assistant.speakReplies)
                    HStack {
                        Button("Stop voice") { assistant.stopSpeaking() }
                        Button("New conversation") { assistant.clear() }
                    }.disabled(assistant.exchanges.isEmpty && assistant.pending.isEmpty)
                    if !assistant.pending.isEmpty { note("Working on your Mac…") }
                    if !assistant.error.isEmpty { note(assistant.error) }
                }
                ForEach(assistant.exchanges.reversed()) { exchange in
                    card {
                        Text(exchange.question).font(.callout.weight(.semibold))
                        Text(exchange.answer).font(.callout).textSelection(.enabled)
                        Button("Copy answer") { desk.copyText(exchange.answer) }
                    }
                }
            }
        }
    }

    private func ask() { assistant.ask(question); question = "" }

    private var agentContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(agents.pending) { event in
                card {
                    title(event.provider + " · " + event.tool, "exclamationmark.shield")
                    note(event.project)
                    ScrollView {
                        Text(event.input).font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 95)
                    HStack {
                        Button("Deny", role: .destructive) { agents.respond(event, allow: false) }
                        Button("Review approval…") { requestToApprove = event }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            card {
                Toggle("Receive agent requests", isOn: $agents.enabled)
                if agents.pending.isEmpty && agents.enabled { note("No approvals waiting.") }
                ForEach(AgentProvider.allCases) { provider in
                    HStack {
                        Text(provider.rawValue).font(.callout.weight(.semibold))
                        Spacer()
                        Button("Connect Project…") { agents.configure(provider, add: true) }
                        Menu { Button("Disconnect Project…") { agents.configure(provider, add: false) } } label: {
                            Image(systemName: "ellipsis")
                        }.menuStyle(.borderlessButton).fixedSize()
                            .accessibilityLabel("\(provider.rawValue) project options")
                    }
                }
                if !agents.status.isEmpty { note(agents.status) }
                note("Restart the agent after connecting. Review new Codex hooks with /hooks.")
            }
            ForEach(agents.recent) { event in
                card {
                    title(agents.eventLabel(event), "terminal")
                    note(event.project)
                }
            }
        }
    }

    private var activityContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            if desk.activity.isEmpty { note("Recent Topdeck activity will appear here.") }
            ForEach(desk.activity) { event in
                card {
                    HStack {
                        Label(event.title, systemImage: event.icon).font(.callout)
                        Spacer()
                        Text(event.date, style: .time).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var chatContent: some View {
        VStack(spacing: 12) {
            AgentAvatar(face: studio.options.face, waiting: !agents.pending.isEmpty, active: !agents.recent.isEmpty)
                .frame(width: 62, height: 62)
            if let event = agents.pending.first {
                Text("A request from " + event.provider + " is waiting.").font(.headline)
                Button("Review request") { app.show(.agents) }
            } else {
                Text("No active conversation").font(.headline)
            }
            Button { app.launchAgentChat(studio.options.defaultAgent) } label: {
                Label("New chat", systemImage: "plus")
            }.buttonStyle(.borderedProminent)
            if !app.chatStatus.isEmpty { note(app.chatStatus) }
            Button("Agent settings…") { app.openPreferences(.integrations) }.buttonStyle(.link)
        }.frame(maxWidth: .infinity).padding(.vertical, 12)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .deckCardSurface(cornerRadius: 12)
    }

    private func title(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.callout.weight(.semibold))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(minWidth: 18, minHeight: 18) }
            .buttonStyle(.bordered)
            .help(label)
            .accessibilityLabel(label)
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
    }
}

func loadFiles(_ providers: [NSItemProvider], into app: Topdeck) -> Bool {
    let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
    for provider in files {
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let fileURL = item as? URL { url = fileURL }
            else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
            else { url = nil }
            if let url, url.isFileURL { DispatchQueue.main.async { _ = app.drop([url]) } }
        }
    }
    return !files.isEmpty
}
