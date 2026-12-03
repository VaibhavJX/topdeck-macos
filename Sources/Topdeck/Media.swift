import AppKit
import CoreAudio
import AudioToolbox
import SwiftUI

final class Media: ObservableObject {
    enum Player: String, CaseIterable, Identifiable {
        case music = "Music"
        case spotify = "Spotify"
        case brave = "Brave"
        var id: String { rawValue }
        var bundleID: String {
            switch self {
            case .music: return "com.apple.Music"
            case .spotify: return "com.spotify.client"
            case .brave: return "com.brave.Browser"
            }
        }
    }

    enum Command: String {
        case refresh = ""
        case toggle = "playpause"
        case next = "next track"
        case previous = "previous track"
    }

    struct Output: Identifiable, Equatable {
        let id: AudioDeviceID
        let name: String
    }

    @Published var player: Player = .music {
        didSet {
            if oldValue != player {
                connected = nil
                browserTabID = nil
                resetPlayback()
                message = "Connect \(player.rawValue) to load playback."
            }
        }
    }
    @Published private(set) var track = ""
    @Published private(set) var artist = ""
    @Published private(set) var playing = false
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var album = ""
    @Published private(set) var embeddedLyrics = ""
    @Published private(set) var artworkURL: URL?
    private var browserTabID: Int?
    private var position: TimeInterval = 0
    private var positionDate = Date.now
    @Published private(set) var busy = false
    @Published private(set) var message = "Connect a player to load playback."
    @Published private(set) var outputs: [Output] = []
    @Published private(set) var selectedOutput = AudioDeviceID(0)
    @Published private(set) var volume: Double?
    private var connected: Player?
    private var pendingSeek: (player: Player, track: String, target: TimeInterval)?

    var onTrackChange: ((String) -> Void)?

    func refreshIfConnected() {
        if connected == player { run(.refresh, interactive: false) }
    }

    func run(_ command: Command, interactive: Bool = true, seekTo: TimeInterval? = nil) {
        let target = seekTo.flatMap { $0.isFinite && duration > 0 ? min(max(0, $0), duration) : nil }
        if busy {
            if let target { pendingSeek = (player, track, target) }
            return
        }
        let current = player
        if NSRunningApplication.runningApplications(withBundleIdentifier: current.bundleID).isEmpty {
            connected = nil
            message = "Open \(current.rawValue) and play a track, then connect here."
            resetPlayback()
            return
        }
        let script: String
        if current == .brave {
            let connectCurrentTab = interactive && command == .refresh && seekTo == nil
            script = BrowserMedia.script(command: command, tabID: connectCurrentTab ? nil : browserTabID, seekTo: target)
        } else {
            script = playbackScript(for: current, command: command, seekTo: target)
        }
        queryPlayer(current, script: script, interactive: interactive)
    }

    func playbackPosition(at date: Date) -> TimeInterval {
        let elapsed = max(0, position + (playing ? date.timeIntervalSince(positionDate) : 0))
        return duration > 0 ? min(duration, elapsed) : elapsed
    }

    private func resetPlayback() {
        track = ""
        artist = ""
        album = ""
        embeddedLyrics = ""
        artworkURL = nil
        playing = false
        position = 0
        duration = 0
        positionDate = .now
    }

    func playbackScript(for current: Player, command: Command, seekTo: TimeInterval? = nil) -> String {
        let action = seekTo.map { "set player position to \($0)" } ?? command.rawValue
        let duration = current == .spotify ? "(duration of current track / 1000)" : "duration of current track"
        // Read each optional field separately. Streams and cloud tracks can omit any one of them.
        let libraryLyrics = current == .music ? "try\nset songLyrics to lyrics of current track as text\nend try" : ""
        let artwork = current == .spotify ? "try\nset coverURL to artwork url of current track as text\nend try" : ""
        return """
        tell application id "\(current.bundleID)"
            \(action)
            set playback to player state as text
            set songName to ""
            set artistName to ""
            set albumName to ""
            set songLyrics to ""
            set coverURL to ""
            set songPosition to "0"
            set songDuration to "0"
            try
                set songDuration to \(duration) as text
            end try
            try
                set songName to name of current track as text
            end try
            try
                set artistName to artist of current track as text
            end try
            try
                set albumName to album of current track as text
            end try
            try
                set songPosition to player position as text
            end try
            \(libraryLyrics)
            \(artwork)
        end tell
        set separator to ASCII character 30
        return playback & separator & songName & separator & artistName & separator & albumName & separator & songPosition & separator & songLyrics & separator & coverURL & separator & songDuration
        """
    }

    private func queryPlayer(_ current: Player, script: String, interactive: Bool) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice

            let result: String?
            do {
                try process.run()
                let bytes = out.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                result = process.terminationStatus == 0 ? String(decoding: bytes, as: UTF8.self) : nil
            } catch {
                result = nil
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                defer {
                    if let pending = self.pendingSeek {
                        self.pendingSeek = nil
                        if self.player == pending.player, !self.track.isEmpty, self.track == pending.track {
                            self.run(.refresh, seekTo: pending.target)
                        }
                    }
                }
                guard self.player == current else { return }
                guard let result else {
                    self.connected = nil
                    self.resetPlayback()
                    self.message = current == .brave
                        ? "Brave couldn’t read the media tab. Check Automation access and Brave’s JavaScript from Apple Events setting."
                        : "Couldn’t control \(current.rawValue). Check Automation access in System Settings."
                    return
                }
                self.updatePlayback(result, from: current, interactive: interactive)
            }
        }
    }

    func updatePlayback(_ result: String, from current: Player, interactive: Bool) {
        connected = current
        let fields = result.trimmingCharacters(in: .newlines).components(separatedBy: "\u{1e}")
        if current == .brave {
            if fields.first == "closed" {
                connected = nil
                browserTabID = nil
                resetPlayback()
                message = "The connected Brave tab closed. Open a media tab and connect again."
                return
            }
            browserTabID = fields.last.flatMap(Int.init)
            if fields.first == "empty" {
                resetPlayback()
                message = "Play audio or video in the connected Brave tab."
                return
            }
        }
        guard fields.count == (current == .brave ? 9 : 8) else {
            resetPlayback()
            message = "The player returned incomplete track information."
            return
        }
        playing = fields[0].lowercased() == "playing"
        let nextTrack = fields[1]
        if !interactive, !nextTrack.isEmpty, nextTrack != track {
            onTrackChange?(nextTrack)
        }
        track = nextTrack
        artist = fields[2]
        album = fields[3]
        position = Self.seconds(fields[4])
        duration = Self.seconds(fields[7])
        positionDate = .now
        let lyrics = fields[5].trimmingCharacters(in: .whitespacesAndNewlines)
        artworkURL = URL(string: fields[6]).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
        embeddedLyrics = lyrics == "missing value" ? "" : lyrics
        message = nextTrack.isEmpty ? "Nothing is queued in \(current.rawValue)." : ""
    }

    static func seconds(_ value: String) -> TimeInterval {
        guard let number = Double(value.replacingOccurrences(of: ",", with: ".")), number.isFinite else { return 0 }
        return max(0, number)
    }

    func openPlayer() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) {
            NSWorkspace.shared.open(url)
        } else {
            message = "\(player.rawValue) isn’t installed."
        }
    }

    func refreshAudio() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var selector = audioAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        if AudioObjectGetPropertyDataSize(system, &selector, 0, nil, &size) == noErr {
            var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
            let result: OSStatus = ids.withUnsafeMutableBytes { buffer in
                guard let base = buffer.baseAddress else { return -1 }
                return AudioObjectGetPropertyData(system, &selector, 0, nil, &size, base)
            }
            if result == noErr {
                let devices = ids.compactMap { id -> Output? in
                    var streams = audioAddress(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
                    var streamSize: UInt32 = 0
                    guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return nil }
                    var nameAddress = audioAddress(kAudioObjectPropertyName)
                    var name: Unmanaged<CFString>?
                    var nameSize = UInt32(MemoryLayout.size(ofValue: name))
                    guard AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &name) == noErr,
                          let name else { return nil }
                    return Output(id: id, name: name.takeRetainedValue() as String)
                }
                if outputs != devices { outputs = devices }
            }
        }
        var outputAddress = audioAddress(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioDeviceID(0)
        var deviceSize = UInt32(MemoryLayout.size(ofValue: device))
        if AudioObjectGetPropertyData(system, &outputAddress, 0, nil, &deviceSize, &device) == noErr,
           selectedOutput != device { selectedOutput = device }
        let currentVolume = volumeAddress(for: selectedOutput).flatMap { address -> Double? in
            var address = address
            var value: Float32 = 0
            var size = UInt32(MemoryLayout.size(ofValue: value))
            guard AudioObjectGetPropertyData(selectedOutput, &address, 0, nil, &size, &value) == noErr else { return nil }
            return Double(value)
        }
        if volume != currentVolume { volume = currentVolume }
    }

    func selectOutput(_ output: AudioDeviceID) {
        var address = audioAddress(kAudioHardwarePropertyDefaultOutputDevice)
        var output = output
        let result = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                                &address, 0, nil, UInt32(MemoryLayout.size(ofValue: output)), &output)
        refreshAudio()
        if result != noErr { message = "Couldn’t switch the default output." }
    }

    func setVolume(_ value: Double) {
        guard var address = volumeAddress(for: selectedOutput) else { return }
        var value = Float32(min(max(value, 0), 1))
        let result = AudioObjectSetPropertyData(selectedOutput, &address, 0, nil,
                                                UInt32(MemoryLayout.size(ofValue: value)), &value)
        if result == noErr { volume = Double(value) }
    }

    private func volumeAddress(for device: AudioDeviceID) -> AudioObjectPropertyAddress? {
        guard device != 0 else { return nil }
        var address = audioAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   scope: kAudioDevicePropertyScopeOutput)
        var writable = DarwinBoolean(false)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &writable) == noErr, writable.boolValue else { return nil }
        return address
    }

    private func audioAddress(_ selector: AudioObjectPropertySelector,
                              scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}


struct MediaTransport: View {
    @ObservedObject var media: Media
    var compact = false
    @State private var scrubbing: TimeInterval?

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 0 : 7) {
            HStack(spacing: compact ? 4 : 10) {
                control(.previous, icon: browser ? "gobackward.15" : "backward.end.fill",
                        label: browser ? "Back 15 seconds" : "Previous track")
                control(.toggle, icon: media.playing ? "pause.fill" : "play.fill",
                        label: media.playing ? "Pause" : "Play")
                control(.next, icon: browser ? "goforward.15" : "forward.end.fill",
                        label: browser ? "Forward 15 seconds" : "Next track")
            }
            .disabled(media.busy || media.track.isEmpty)
            if !compact && media.duration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let position = scrubbing ?? media.playbackPosition(at: timeline.date)
                    HStack(spacing: 7) {
                        Text(time(position))
                        Slider(value: Binding(get: { position }, set: { scrubbing = $0 }),
                               in: 0...media.duration,
                               onEditingChanged: { dragging in
                            if !dragging, let target = scrubbing {
                                media.run(.refresh, seekTo: target)
                                scrubbing = nil
                            }
                        })
                        .accessibilityLabel("Playback position")
                        Text(time(media.duration))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: media.track) { _, _ in scrubbing = nil }
        .onChange(of: media.player) { _, _ in scrubbing = nil }
    }

    private var browser: Bool { media.player == .brave }

    private func control(_ command: Media.Command, icon: String, label: String) -> some View {
        Button { media.run(command) } label: {
            Image(systemName: icon)
                .font(.system(size: command == .toggle ? 15 : 12, weight: .semibold))
                .frame(width: compact ? 30 : 36, height: compact ? 25 : 30)
                .background(command == .toggle ? Color.white.opacity(0.12) : .clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private func time(_ value: TimeInterval) -> String {
        Duration.seconds(value).formatted(.time(pattern: .minuteSecond))
    }
}
