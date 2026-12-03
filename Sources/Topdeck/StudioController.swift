import AppKit
import Carbon
import SwiftUI

enum PreferencesPage:String,CaseIterable,Identifiable {
    case general="General",appearance="Appearance",store="Store",sounds="Sounds",notifications="Notifications",shortcuts="Shortcuts",integrations="Integrations",murmure="Murmure",keyboard="Keyboard",voice="Voice",permissions="Permissions",privacy="Privacy",diagnostics="Diagnostics"
    var id:Self{self}
    var icon:String {
        switch self {
        case .general:return "slider.horizontal.3";case .appearance:return "rectangle.on.rectangle";case .store:return "square.grid.2x2"
        case .sounds:return "speaker.wave.2";case .notifications:return "bell";case .shortcuts:return "command"
        case .integrations:return "point.3.connected.trianglepath.dotted";case .murmure:return "water.waves";case .keyboard:return "keyboard"
        case .voice:return "waveform";case .permissions:return "checkmark.shield";case .privacy:return "hand.raised";case .diagnostics:return "stethoscope"
        }
    }
}
@MainActor extension Topdeck {
    func screenID(_ screen:NSScreen)->String {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
    }
    func displayForNotch()->NSScreen? {
        let screens=NSScreen.screens
        if studio.options.placement != .notch,let activeScreenID,let screen=screens.first(where:{screenID($0)==activeScreenID}) {return screen}
        if studio.options.placement == .auto,let under=screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) {return under}
        return screens.first(where:{$0.safeAreaInsets.top>0}) ?? NSScreen.main ?? screens.first
    }
    func openPreferences(_ page:PreferencesPage) {
        preferencesPage=page
        hide()
        if preferencesWindow == nil {
            let window=NSWindow(contentRect:CGRect(x:0,y:0,width:1000,height:675),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
            window.title="Topdeck Settings";window.titleVisibility = .hidden;window.titlebarAppearsTransparent=true
            window.isReleasedWhenClosed=false;window.minSize=CGSize(width:755,height:490)
            window.contentView=NSHostingView(rootView:StudioWindow(app:self,studio:studio,tabs:tabs,desk:desk,dictation:dictation))
            window.setFrameAutosaveName("TopdeckStudioSettings");window.center()
            NotificationCenter.default.addObserver(self, selector: #selector(preferencesClosed), name: NSWindow.willCloseNotification, object: window)
            preferencesWindow=window
        }
        updateWindowTheme()
        NSApp.activate();preferencesWindow?.makeKeyAndOrderFront(nil)
    }
    @objc func preferencesClosed(){ capturingShortcut = false }
    func updateWindowTheme() {
        switch studio.options.windowTheme {
        case "Light":preferencesWindow?.appearance=NSAppearance(named:.aqua)
        case "Dark":preferencesWindow?.appearance=NSAppearance(named:.darkAqua)
        default:preferencesWindow?.appearance=nil
        }
    }
    func beginHomeEditor(){show(.today);editingHome=true}
    func editBar(){show();editingTabs.toggle()}
    func beginPositioning(){
        if studio.options.placement == .notch {studio.options.placement = .island}
        guard !positioning, let screen=displayForNotch() else{return}
        islandSavedExpansion=expanded
        hide()
        let frame=notch.frame(expanded:false)
        positioning=true
        let window=NSPanel(contentRect:CGRect(x:frame.midX-174,y:min(screen.frame.maxY-62,frame.minY-4),width:348,height:35),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.isOpaque=false;window.backgroundColor = .clear;window.hasShadow=true
        window.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+4)
        window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];window.hidesOnDeactivate=false
        window.contentView=NSHostingView(rootView:IslandPositionBar(app:self))
        positioningWindow=window;window.orderFrontRegardless()
    }
    func finishPositioning(save:Bool){
        guard let window=positioningWindow else{return}
        if save, let screen=window.screen ?? displayForNotch(){
            let frame=screen.frame
            let point=window.frame
            activeScreenID=screenID(screen)
            UserDefaults.standard.set(activeScreenID,forKey:"island.screen")
            studio.options.islandPositions[screenID(screen)]=[min(1,max(0,(point.midX-frame.minX)/frame.width)),min(1,max(0,(frame.maxY-point.maxY)/frame.height))]
        }
        window.orderOut(nil);positioningWindow=nil;positioning=false
        placePanels()
        if islandSavedExpansion {show()}
    }
    func feedback(_ event:NotchEvent,preview:Bool=false) {
        guard let screen=displayForNotch(),!capturing else{return}
        effects.present(event,options:studio.options,screen:screen,layout:notch,expanded:expanded,preview:preview,onBattery:!desk.charging)
    }
    func connectStudio(){
        activeScreenID=UserDefaults.standard.string(forKey:"island.screen")
        dictation.enabled=studio.options.dictationEnabled
        dictation.onTranscript = { [weak self] text in self?.history.save(text) }
        desk.onCopy = { [weak self] in self?.feedback(.copy) }
        desk.onFiles = { [weak self] urls in self?.feedback(.file(urls.first)) }
        today.onRain = { [weak self] time in
            guard let self,self.studio.options.rainAlert,!self.studio.options.meeting else{return}
            self.desk.announce("Rain expected at "+time.formatted(date:.omitted,time:.shortened),"cloud.rain")
            self.feedback(.rain)
        }
        if let screen=displayForNotch(){effects.sampleWallpaper(on:screen)}
        arrivals.configure(enabled:studio.options.externalPreviews)
        release.automatic(studio.options)
        studio.changed = { [weak self] old,next in
            guard let self else{return}
            if old.placement != next.placement || old.islandPositions != next.islandPositions {self.placePanels()}
            if old.windowTheme != next.windowTheme {self.updateWindowTheme()}
            if old.caseLights != next.caseLights || old.modifierShortcut != next.modifierShortcut || old.modifierMask != next.modifierMask || old.deviceTicks != next.deviceTicks || old.dictationEnabled != next.dictationEnabled {
                self.dictation.cancel(); self.dictation.enabled=next.dictationEnabled;self.refreshKeyMonitor()
            }
            if old.externalPreviews != next.externalPreviews {self.arrivals.configure(enabled:next.externalPreviews)}
            if old.liveSpectrum != next.liveSpectrum {SystemSpectrum.shared.setEnabled(next.liveSpectrum)}
            if old.autoUpdates != next.autoUpdates || old.updateFeed != next.updateFeed {self.release.automatic(next)}
            if next.meeting {self.effects.stop()}
        }
        if studio.options.liveSpectrum && CGPreflightScreenCaptureAccess(){SystemSpectrum.shared.setEnabled(true)}
    }
    func refreshStudioSignals() {
        if let current=desk.battery,let previous=lastBattery,!desk.charging {
            if previous>5 && current<=5 {feedback(.battery(true))}
            else if previous>20 && current<=20 {feedback(.battery(false))}
        }
        lastBattery=desk.battery
        if studio.options.rainAlert {today.refreshWeatherIfStale()}
    }
    func handleStudioKey(_ event:NSEvent)->Bool {
        guard !capturingShortcut else { return true }
        let config=studio.options
        if event.type == .systemDefined {
            if event.subtype.rawValue==8 {
                let key=Int((event.data1>>16)&0xffff),press=(event.data1>>8)&0xff == 0x0a
                if press && [0,1,2,3,7].contains(key) {
                    if config.deviceTicks {sounds.keyboard(.biscuit,options:config)}
                    if desk.shortcutFeedback {feedback(.volume)}
                }
            }
            return true
        }
        let mask=event.modifierFlags.intersection([.function,.shift,.control,.option,.command])
        if event.type == .flagsChanged {
            let caps=event.modifierFlags.contains(.capsLock)
            if config.caseLights && !config.meeting && (caps != previousCaps || mask == .shift) {
                let text=caps != previousCaps ? (caps ? "Caps Lock on" : "Caps Lock off") : "Shift"
                desk.announce(text,"capslock");feedback(.key(text))
            }
            previousCaps=caps
            guard config.dictationEnabled,config.modifierShortcut != "Control + Option + D" else{return true}
            let expected:NSEvent.ModifierFlags = config.modifierShortcut == "Fn" ? .function : config.modifierShortcut == "Shift" ? .shift : NSEvent.ModifierFlags(rawValue:config.modifierMask)
            let held = !expected.isEmpty && mask == expected
            if held && !modifierHeld {
                modifierHeld=true
                if !handsFree {
                    let pending=DispatchWorkItem { [weak self] in
                        guard let self,self.modifierHeld else{return}
                        self.modifierStarted=true;self.dictation.shortcutPressed()
                    }
                    pendingModifier=pending;DispatchQueue.main.asyncAfter(deadline:.now()+0.24,execute:pending)
                }
            } else if !held && modifierHeld {
                pendingModifier?.cancel();modifierHeld=false
                if modifierStarted {dictation.shortcutReleased();modifierStarted=false}
            }
            return true
        }
        if event.type == .keyDown,event.keyCode==kVK_Escape,dictation.preparing || dictation.recording {
            dictation.cancel();pendingModifier?.cancel();handsFree=false;modifierStarted=false;return true
        }
        if event.type == .keyDown,modifierHeld,event.keyCode==kVK_Space,!event.isARepeat {
            pendingModifier?.cancel()
            if handsFree {
                if dictation.recording {dictation.toggle()} else if dictation.preparing {dictation.cancel()}
                handsFree=false
            } else {
                if !modifierStarted {dictation.shortcutPressed();modifierStarted=true}
                dictation.holdHandsFree();handsFree=true
            }
            return true
        }
        if event.type == .keyDown,modifierHeld,!modifierStarted {pendingModifier?.cancel()}
        if desk.keyboardSounds,!event.isARepeat,(event.type == .keyDown || (event.type == .keyUp && config.keyboard == .marine)) {
            sounds.keyboard(config.keyboard,options:config,release:event.type == .keyUp)
        }
        return false
    }
    func launchAgentChat(_ provider:String) {
        let home=FileManager.default.homeDirectoryForCurrentUser
        let command=provider == "Claude Code" ? "claude" : "codex"
        var candidates=["/opt/homebrew/bin/","/usr/local/bin/",home.appendingPathComponent(".local/bin").path+"/"].map{$0+command}
        if command=="codex"{candidates.append("/Applications/Codex.app/Contents/Resources/codex")}
        guard let executable=candidates.first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else{
            chatStatus="Install \(provider) on this Mac to start a session.";return
        }
        let chooser=NSOpenPanel();chooser.title="Choose a project for \(provider)";chooser.prompt="Start chat";chooser.canChooseFiles=false;chooser.canChooseDirectories=true
        NSApp.activate()
        guard chooser.runModal() == .OK,let folder=chooser.url else{return}
        func quote(_ text:String)->String{"'"+text.replacingOccurrences(of:"'",with:"'\\''")+"'"}
        do {
            let script=FileManager.default.temporaryDirectory.appendingPathComponent("Topdeck-\(command)-\(UUID().uuidString).command")
            let contents="#!/bin/zsh\n/bin/rm -f -- \"$0\"\ncd -- "+quote(folder.path)+" || exit 1\nexec "+quote(executable)+"\n"
            try Data(contents.utf8).write(to:script,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
            let terminal=URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app")
            NSWorkspace.shared.open([script],withApplicationAt:terminal,configuration:NSWorkspace.OpenConfiguration()){[weak self] _,error in
                DispatchQueue.main.async {self?.chatStatus=error?.localizedDescription ?? "\(provider) chat opened in \(folder.lastPathComponent)."}
                if error != nil {try? FileManager.default.removeItem(at:script)}
            }
        } catch {chatStatus=error.localizedDescription}
    }
}
private struct IslandPositionBar:View {
    @ObservedObject var app:Topdeck
    @State private var start:NSPoint?
    @State private var mouse:NSPoint?
    var body:some View {
        HStack {
            Label("Drag the island",systemImage:"arrow.up.and.down.and.arrow.left.and.right").frame(maxWidth:.infinity)
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0,coordinateSpace:.global)
                    .onChanged{ _ in
                        guard let window=app.positioningWindow else{return}
                        let current=NSEvent.mouseLocation
                        if start==nil {start=window.frame.origin;mouse=current}
                        if let start,let mouse {window.setFrameOrigin(NSPoint(x:start.x+current.x-mouse.x,y:start.y+current.y-mouse.y))}
                    }.onEnded{_ in start=nil;mouse=nil})
            Button("Confirm position"){app.finishPositioning(save:true)}
            Button {app.finishPositioning(save:false)} label:{Image(systemName:"xmark")}.accessibilityLabel("Cancel positioning")
        }.font(.caption.weight(.medium)).padding(.horizontal,10).frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(.black,in:Capsule()).environment(\.colorScheme,.dark)
    }
}
@MainActor final class ReleaseCheck:ObservableObject {
    @Published var message=""
    @Published private(set) var download:URL?
    private var lastFeed="", lastCheck=Date.distantPast
    private var request:Task<Void,Never>?
    func automatic(_ options:StudioOptions){
        guard options.autoUpdates,!options.updateFeed.isEmpty,options.updateFeed != lastFeed || Date.now.timeIntervalSince(lastCheck)>86400 else{return}
        check(options.updateFeed)
    }
    func check(_ feed:String){
        request?.cancel();download=nil
        guard let url=URL(string:feed),url.scheme=="https",url.host != nil else{message="Enter the HTTPS release feed for your build.";return}
        message="Checking…";lastFeed=feed;lastCheck = .now
        request=Task {
            struct Release:Decodable {let version:String;let download:URL}
            do {
                let (data,response)=try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:12))
                guard !Task.isCancelled else{return}
                guard (response as? HTTPURLResponse)?.statusCode==200,data.count<1_000_000 else{throw URLError(.badServerResponse)}
                let release=try JSONDecoder().decode(Release.self,from:data)
                guard release.download.scheme == "https",release.download.host != nil else{throw URLError(.badURL)}
                let installed=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.3"
                if release.version.compare(installed,options:.numeric) == .orderedDescending {
                    self.download=release.download;message="Version \(release.version) is available."
                } else {message="You have the current version in this feed."}
            } catch {if !Task.isCancelled {message="Couldn’t read the release feed. \(error.localizedDescription)"}}
        }
    }
}
