import AppKit
import AVFoundation
import EventKit
import ServiceManagement
import Speech
import SwiftUI

struct StudioWindow:View {
    @ObservedObject var app:Topdeck
    @ObservedObject var studio:Studio
    @ObservedObject var tabs:NotchTabs
    @ObservedObject var desk:Desk
    @ObservedObject var dictation:Dictation
    @State private var cue=Cue.start
    @State private var feed=""
    @State private var recordingShortcut=false
    @State private var selectionMask:UInt=0
    @AppStorage("diagnostics.localCounts") private var keepCounts=false
    var body:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:9){AgentAvatar(face:studio.options.face).frame(width:35,height:35);Text("Topdeck").font(.system(size:25,weight:.bold,design:.rounded))}
                    .padding(.top,28).padding(.bottom,15).padding(.leading,12)
                ScrollView {VStack(alignment:.leading,spacing:2) {
                    sidebar("Settings",[.general,.appearance,.store,.sounds,.notifications,.shortcuts])
                    sidebar("Your tools",[.integrations,.murmure,.keyboard,.voice])
                    sidebar("This Mac",[.permissions,.privacy,.diagnostics])
                }}
                Text("Topdeck "+(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3")).font(.caption2).foregroundStyle(.secondary).padding(12)
            }.padding(.horizontal,8).frame(width:170)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack{Text(app.preferencesPage.rawValue).font(.system(size:25,weight:.bold,design:.rounded));Spacer();Image(systemName:app.preferencesPage.icon).font(.title2)}
                    content
                }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
            }.id(app.preferencesPage).background(Color(nsColor:.windowBackgroundColor))
        }.background(Color(nsColor:.controlBackgroundColor))
        .environment(\.locale,studio.options.locale=="System" ? .current : Locale(identifier:studio.options.locale))
        .onAppear{feed=studio.options.updateFeed}
        .onChange(of:app.preferencesPage){_,_ in recordingShortcut=false;app.capturingShortcut=false}
        .onDisappear{app.capturingShortcut=false}
    }
    @ViewBuilder private func sidebar(_ title:String,_ pages:[PreferencesPage])->some View {
        Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.leading,10).padding(.top,9).padding(.bottom,3)
        ForEach(pages){page in
            Button {app.preferencesPage=page} label:{
                HStack(spacing:9){Image(systemName:page.icon).frame(width:16);Text(page.rawValue);Spacer()}
                    .font(.system(size:12,weight:page==app.preferencesPage ? .semibold : .regular))
                    .padding(.horizontal,10).frame(height:25)
                    .background(page==app.preferencesPage ? Color.accentColor.opacity(0.12) : .clear,in:RoundedRectangle(cornerRadius:7))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(page==app.preferencesPage ? .isSelected : [])
        }
    }
    @ViewBuilder private var content:some View {
        switch app.preferencesPage {
        case .appearance:AppearanceStudio(app:app,studio:studio)
        case .store:TabStore(tabs:tabs)
        case .general:general
        case .sounds:sounds
        case .keyboard:keyboard
        case .murmure,.shortcuts:shortcuts
        case .integrations:IntegrationSettings(agents:app.agents)
        case .voice:VoiceSettings(app:app,assistant:app.assistant)
        case .notifications:
            PrefBox("Agent notifications"){
                Toggle("Show agent activity in the notch",isOn:$studio.options.agentAlerts)
                Toggle("Open requests for review",isOn:$studio.options.showAgentPanel)
                Toggle("Meeting mode",isOn:$studio.options.meeting)
            }
            PrefBox("Notification Center"){NotificationHistoryPage()}
        case .permissions:PermissionList()
        case .privacy:
            PrefBox("Stored on this Mac"){
                Toggle("Keep clipboard history while running",isOn:$desk.trackClipboard)
                Text("Saved dictations and notes are stored in your Topdeck application support folder.").font(.caption).foregroundStyle(.secondary)
                Button("Open dictation history"){app.preferencesWindow?.orderOut(nil);app.show(.dictations)}
                Toggle("Keep anonymous feature counts on this Mac",isOn:$keepCounts)
                    .onChange(of:keepCounts){_,value in if !value {UserDefaults.standard.removeObject(forKey:"diagnostics.counts")}}
            }
        case .diagnostics:DiagnosticsView(app:app)
        }
    }
    private var general:some View {
        Group {
            PrefBox("Updates") {
                VersionFeed(viewModel:app.release,feed:$feed,studio:studio)
            }
            PrefBox("Window appearance"){
                Picker("Theme",selection:$studio.options.windowTheme){ForEach(["System","Light","Dark"],id:\.self){Text($0).tag($0)}}
            }
            PrefBox("Your defaults"){
                Picker("Date and number language",selection:$studio.options.locale){
                    Text("System language").tag("System");Text("English").tag("en");Text("Français").tag("fr");Text("हिन्दी").tag("hi")
                }
                Picker("Default agent",selection:$studio.options.defaultAgent){Text("Codex").tag("Codex");Text("Claude Code").tag("Claude Code")}.pickerStyle(.segmented)
            }
            PrefBox("Day to day"){
                Toggle("Launch Topdeck at login",isOn:Binding(get:{SMAppService.mainApp.status == .enabled},set:app.setLogin))
                if !app.loginStatus.isEmpty{Text(app.loginStatus).font(.caption)}
                Toggle("Keep the Mac from sleeping",isOn:Binding(get:{desk.awake},set:{_ in desk.toggleAwake()}))
                Toggle("Meeting mode",isOn:$studio.options.meeting)
                Text("Meeting mode quiets automatic sounds and hides incoming previews.").font(.caption).foregroundStyle(.secondary)
                Toggle("Show the collapsed notch",isOn:$app.dockVisible)
            }
            Button("Quit Topdeck"){NSApp.terminate(nil)}
        }
    }
    private var sounds:some View {
        Group {
            PrefBox("Sound feedback"){ChoicePicker("Sound feedback",selection:$studio.options.sounds)}
            Picker("Sound event",selection:$cue){ForEach(Cue.allCases){Text($0.rawValue).tag($0)}}.pickerStyle(.segmented)
            PrefBox(cue.rawValue){
                ForEach(CueSound.allCases){style in
                    HStack {
                        Button {studio.options.cueSounds[cue.rawValue]=style} label:{
                            Label(style.rawValue,systemImage:(studio.options.cueSounds[cue.rawValue] ?? .classic)==style ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.plain)
                        Spacer()
                        Button {app.sounds.cue(cue,options:studio.options,preview:true,style:style)} label:{Image(systemName:"play.fill")}.accessibilityLabel("Preview "+style.rawValue)
                    }
                }
                Slider(value:$studio.options.soundVolume,in:0...1){Text("Cue volume")}
            }
            PrefBox("System controls"){Toggle("Volume and brightness ticks",isOn:$studio.options.deviceTicks);monitorAccess}
        }
    }
    private var keyboard:some View {
        PrefBox("Keyboard sounds"){
            Toggle("Mechanical keyboard sounds",isOn:$desk.keyboardSounds)
                .onChange(of:desk.keyboardSounds){_,_ in app.refreshKeyMonitor()}
            ForEach(KeySound.allCases){sound in
                HStack {
                    Button {studio.options.keyboard=sound;app.sounds.keyboard(sound,options:studio.options,preview:true)} label:{
                        Label(sound.rawValue,systemImage:studio.options.keyboard==sound ? "checkmark.circle.fill" : "circle")
                    }.buttonStyle(.plain)
                    Spacer()
                    Button {app.sounds.keyboard(sound,options:studio.options,preview:true)} label:{Image(systemName:"play.fill")}.accessibilityLabel("Preview "+sound.rawValue)
                }
            }
            Slider(value:$studio.options.keyVolume,in:0...1){Text("Keyboard volume")}
            monitorAccess
        }
    }
    private var shortcuts:some View {
        Group {
            if app.preferencesPage == .shortcuts {
                PrefBox("Global shortcuts"){
                    Text("⌃⌥J   Open or collapse Topdeck");Text("⌃⌥4   Select a screenshot");Text("⌘1–9   Select a visible tab");Text("Escape   Collapse or cancel dictation")
                    Toggle("Show keyboard shortcut feedback",isOn:$desk.shortcutFeedback).onChange(of:desk.shortcutFeedback){_,_ in app.refreshKeyMonitor()}
                    if !app.hotkeyStatus.isEmpty{Text(app.hotkeyStatus).font(.caption)}
                }
            }
            PrefBox("Local dictation"){
                Toggle("Enable local dictation",isOn:$studio.options.dictationEnabled)
                Picker("Dictation language",selection:$dictation.language){ForEach(Dictation.languages,id:\.self){language in Text(language=="Automatic" ? "System language" : Locale.current.localizedString(forIdentifier:language) ?? language).tag(language)}}
                Toggle("Insert into the original text field",isOn:$dictation.insertInField)
                Text("Text also appears in Murmure. Insertion uses Accessibility access.").font(.caption).foregroundStyle(.secondary)
            }
            PrefBox("Your shortcut"){
                LabeledContent("Dictation shortcut",value:studio.options.modifierShortcut)
                HStack {
                    ForEach(["Fn","Shift","Control + Option + D"],id:\.self){name in
                        Button("Use "+name){dictation.shortcutMode = .hold;studio.options.modifierShortcut=name}
                    }
                    Button("Change shortcut…"){selectionMask=0;app.capturingShortcut=true;recordingShortcut=true}
                }
                if recordingShortcut {
                    ModifierRecorder(mask:$selectionMask).frame(height:32)
                    HStack {
                        Button("Use "+modifierName(selectionMask)){
                            studio.options.modifierMask=selectionMask
                            studio.options.modifierShortcut=modifierName(selectionMask);dictation.shortcutMode = .hold
                            recordingShortcut=false;app.capturingShortcut=false
                        }.disabled(selectionMask==0)
                        Button("Cancel"){recordingShortcut=false;app.capturingShortcut=false}
                    }
                }
                if studio.options.modifierShortcut=="Control + Option + D" {
                    Picker("Shortcut behavior",selection:$dictation.shortcutMode){Text("Hold to speak").tag(DictationShortcutMode.hold);Text("Press to toggle").tag(DictationShortcutMode.toggle)}.pickerStyle(.segmented)
                } else {Text("Hold to speak. Add Space for hands-free dictation. Press the same combination again to finish.").font(.caption)}
                monitorAccess
            }
        }
    }
    @ViewBuilder private var monitorAccess:some View {
        if !app.monitorsKeys {
            Button("Enable Input Monitoring"){app.refreshKeyMonitor(requestAccess:true);privacyPane("ListenEvent")}
            Text("Global modifier shortcuts, keyboard sounds and case lights use Input Monitoring.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
struct PrefBox<Content:View>:View {
    let title:String
    @ViewBuilder var content:Content
    init(_ title:String,@ViewBuilder _ content:()->Content){self.title=title;self.content=content()}
    var body:some View{
        VStack(alignment:.leading,spacing:13){Text(title).font(.headline);content}
            .padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:14))
            .overlay{RoundedRectangle(cornerRadius:14).strokeBorder(Color.primary.opacity(0.07))}
    }
}
struct ChoicePicker<T:NamedChoice>:View {
    let title:String
    @Binding var selection:T
    init(_ title:String,selection:Binding<T>){self.title=title;_selection=selection}
    var body:some View{Picker(title,selection:$selection){ForEach(Array(T.allCases)){item in Text(item.rawValue).tag(item)}}.pickerStyle(.segmented)}
}
private struct VersionFeed:View {
    @ObservedObject var viewModel:ReleaseCheck
    @Binding var feed:String
    @ObservedObject var studio:Studio
    var body:some View{
        HStack {Text("Topdeck "+(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""));Spacer()
            Button("Check for updates"){studio.options.updateFeed=feed;viewModel.check(feed)}}
        DisclosureGroup("Personal release feed"){TextField("HTTPS feed URL",text:$feed).textFieldStyle(.roundedBorder).onSubmit{studio.options.updateFeed=feed}}
        Toggle("Check for updates automatically",isOn:$studio.options.autoUpdates)
        if !viewModel.message.isEmpty{Text(viewModel.message).font(.caption)}
        if let url=viewModel.download{Link("Open release download",destination:url)}
    }
}
struct TabStore:View {
    @ObservedObject var tabs:NotchTabs
    private let first:[Page]=[.chat,.clipboard,.shelf,.reminders,.focus,.prompter,.dictations,.notes]
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            PrefBox("Your tab bar"){Text(tabs.visible.map(\.rawValue).joined(separator:"  ·  ")).font(.callout);Text("\(tabs.visible.count) of 9 slots").font(.caption).foregroundStyle(.secondary)}
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],alignment:.leading,spacing:10) {
                ForEach(first+Page.allCases.filter{$0 != .today && $0 != .settings && !first.contains($0)}){page in
                    PrefBox(page.rawValue){
                        Image(systemName:page.icon).foregroundStyle(.tint)
                        Text(page.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(minHeight:27,alignment:.topLeading)
                        let pinned=tabs.visible.contains(page)
                        Button(pinned ? "Remove from bar" : "Add to bar"){if pinned{tabs.remove(page)}else{tabs.add(page)}}
                            .disabled(!pinned && tabs.visible.count>=9).accessibilityLabel((pinned ? "Remove " : "Add ")+page.rawValue+(pinned ? " from bar" : " to bar"))
                    }
                }
            }
        }
    }
}
extension Page {
    var summary:String {
        switch self {
        case .chat:return "Start a chat or review agent activity."
        case .clipboard:return "Search and reuse recent copies."
        case .shelf:return "Keep files handy and drag them into your work."
        case .reminders:return "Create and complete Apple Reminders."
        case .focus:return "Run a focus session or a quick timer."
        case .prompter:return "Read a script just below the camera."
        case .dictations:return "Find and copy saved dictations."
        case .notes:return "Write and search local notes."
        case .calendar:return "See today’s events."
        case .weather:return "Check your city’s forecast."
        case .voice:return "Dictate or ask the on-device assistant."
        case .agents:return "Connect projects and review tool requests."
        case .media:return "Control playback and read lyrics."
        case .interview:return "Transcribe Mac audio and practice an answer."
        case .notifications:return "Search recent Notification Center items."
        case .activity:return "Review recent Topdeck events."
        default:return rawValue
        }
    }
}
private struct IntegrationSettings:View {
    @ObservedObject var agents:Agents
    var body:some View{PrefBox("Agent projects"){
        Toggle("Receive agent requests",isOn:$agents.enabled)
        ForEach(AgentProvider.allCases){provider in HStack{Text(provider.rawValue);Spacer();Button("Connect project…"){agents.configure(provider,add:true)};Button("Disconnect…"){agents.configure(provider,add:false)}}}
        if !agents.status.isEmpty {Text(agents.status).font(.caption)}
        Text("Restart the agent session after connecting a project.").font(.caption).foregroundStyle(.secondary)
    }}
}
private struct VoiceSettings:View {
    @ObservedObject var app:Topdeck
    @ObservedObject var assistant:Assistant
    var body:some View{PrefBox("Voice assistant"){
        Toggle("Read replies aloud",isOn:$assistant.speakReplies)
        if let reason=assistant.availability{Text(reason).font(.caption).foregroundStyle(.secondary)}
        Button("Open Voice"){app.preferencesWindow?.orderOut(nil);app.show(.voice)}
    }}
}
func privacyPane(_ name:String){if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+name){NSWorkspace.shared.open(url)}}
private struct PermissionList:View {
    @State private var refresh=0
    var body:some View {
        PrefBox("Mac permissions"){
            ForEach([("Microphone","Microphone",AVCaptureDevice.authorizationStatus(for:.audio) == .authorized),("Speech recognition","SpeechRecognition",SFSpeechRecognizer.authorizationStatus() == .authorized),("Accessibility","Accessibility",AXIsProcessTrusted()),("Input Monitoring","ListenEvent",CGPreflightListenEventAccess()),("Screen & System Audio Recording","ScreenCapture",CGPreflightScreenCaptureAccess()),("Calendar","Calendars",EKEventStore.authorizationStatus(for:.event) == .fullAccess),("Reminders","Reminders",EKEventStore.authorizationStatus(for:.reminder) == .fullAccess)],id:\.0){item in
                HStack{Text(item.0);Spacer();Text(item.2 ? "Allowed" : "Review access").foregroundStyle(.secondary);Button("Settings"){privacyPane(item.1)}}
            }
            Button("Refresh status"){refresh+=1}
        }.id(refresh)
    }
}
private struct DiagnosticsView:View {
    @ObservedObject var app:Topdeck
    @State private var counts=UserDefaults.standard.dictionary(forKey:"diagnostics.counts") ?? [:]
    var body:some View{PrefBox("This Mac"){
        LabeledContent("System",value:ProcessInfo.processInfo.operatingSystemVersionString)
        LabeledContent("Display",value:app.displayForNotch()?.localizedName ?? "Unavailable")
        LabeledContent("Audio outputs",value:String(app.media.outputs.count))
        LabeledContent("Global shortcuts",value:app.hotkeyStatus.isEmpty ? "Registered" : app.hotkeyStatus)
        ForEach(counts.keys.sorted(),id:\.self){name in LabeledContent(name,value:String(describing:counts[name] ?? 0))}
        Button("Refresh diagnostics"){counts=UserDefaults.standard.dictionary(forKey:"diagnostics.counts") ?? [:]}
    }}
}
private func modifierName(_ raw:UInt)->String{
    let flags=NSEvent.ModifierFlags(rawValue:raw)
    let values:[(NSEvent.ModifierFlags,String)]=[(.control,"Control"),(.option,"Option"),(.shift,"Shift"),(.command,"Command"),(.function,"Fn")]
    let parts=values.compactMap{flags.contains($0.0) ? $0.1 : nil}
    return parts.isEmpty ? "modifiers" : parts.joined(separator:" + ")
}
private struct ModifierRecorder:NSViewRepresentable {
    @Binding var mask:UInt
    final class Capture:NSTextField {
        var changed:((UInt)->Void)?
        override var acceptsFirstResponder:Bool{true}
        override func flagsChanged(with event:NSEvent) {
            let flags=event.modifierFlags.intersection([.shift,.control,.option,.command,.function])
            if !flags.isEmpty {changed?(flags.rawValue)}
        }
    }
    func makeNSView(context:Context)->Capture{
        let view=Capture(labelWithString:"Hold the modifier or pair you want to use.")
        view.changed={mask=$0}
        DispatchQueue.main.async{view.window?.makeFirstResponder(view)}
        return view
    }
    func updateNSView(_ nsView:Capture,context:Context){nsView.stringValue=mask==0 ? "Hold the modifier or pair you want to use." : modifierName(mask)}
}
