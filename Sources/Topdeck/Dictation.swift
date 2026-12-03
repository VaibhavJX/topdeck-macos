import AppKit
import AVFoundation
import Speech

final class Dictation: ObservableObject {
    static let languages = ["Automatic", "en-US", "en-GB", "fr-FR", "es-ES", "de-DE", "it-IT", "hi-IN"]

    var onTranscript: ((String) -> Void)?
    var enabled = true
    @Published private(set) var level = 0.0
    @Published var text = ""
    @Published private(set) var status = "Ready"
    @Published private(set) var recording = false
    @Published private(set) var preparing = false
    @Published var shortcutMode: DictationShortcutMode {
        didSet { defaults.set(shortcutMode.rawValue, forKey: "dictationShortcutMode") }
    }
    @Published var insertInField: Bool {
        didSet { defaults.set(insertInField, forKey: "insertShortcutDictation") }
    }
    @Published var language: String {
        didSet { defaults.set(language, forKey: "dictationLanguage") }
    }

    private let defaults: UserDefaults
    private let authorizeSpeech: (@escaping (SFSpeechRecognizerAuthorizationStatus) -> Void) -> Void
    private lazy var engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var session: UUID?
    private var tapInstalled = false
    private var finishing = false
    private var shortcutDown = false
    private var heldSession: UUID?
    private var waitingForRelease = false
    private var shouldInsert = false
    private var originalField: DictationField?
    private var stopTimeout: DispatchWorkItem?

    init(defaults: UserDefaults = .standard,
         authorizeSpeech: @escaping (@escaping (SFSpeechRecognizerAuthorizationStatus) -> Void) -> Void = SFSpeechRecognizer.requestAuthorization) {
        self.defaults = defaults
        self.authorizeSpeech = authorizeSpeech
        shortcutMode = defaults.string(forKey: "dictationShortcutMode").flatMap(DictationShortcutMode.init(rawValue:)) ?? .hold
        insertInField = defaults.bool(forKey: "insertShortcutDictation")
        let saved = defaults.string(forKey: "dictationLanguage")
        language = saved.flatMap { Self.languages.contains($0) ? $0 : nil } ?? "Automatic"
    }

    func toggle() {
        if recording { stop() }
        else if !preparing { start() }
    }

    func shortcutPressed() {
        guard !shortcutDown else { return }
        shortcutDown = true
        if shortcutMode == .toggle, recording {
            stop()
        } else if !preparing && !recording {
            start(insert: insertInField)
            if shortcutMode == .hold { heldSession = session }
        }
    }

    func shortcutReleased() {
        shortcutDown = false
        guard let held = heldSession, session == held else { return }
        heldSession = nil
        if waitingForRelease {
            complete()
        } else if recording {
            stop()
        } else if preparing && !finishing {
            end("Hold the shortcut again when ready to speak.")
        }
    }

    private func start(insert: Bool = false) {
        guard enabled else { status = "Enable local dictation in Settings."; return }
        end("Ready")
        shouldInsert = insert
        originalField = insert ? DictationField.capture() : nil
        let id = UUID()
        session = id
        preparing = true
        status = "Checking permissions…"

        authorizeSpeech { [weak self] speech in
            DispatchQueue.main.async {
                guard let self, self.session == id else { return }
                guard speech == .authorized else {
                    self.end("Allow Speech Recognition in System Settings.")
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { allowed in
                    DispatchQueue.main.async {
                        guard self.session == id else { return }
                        guard allowed else {
                            self.end("Allow Microphone access in System Settings.")
                            return
                        }
                        self.beginCapture(id)
                    }
                }
            }
        }
    }

    private func beginCapture(_ id: UUID) {
        guard let recognizer = SFSpeechRecognizer(locale: language == "Automatic" ? .current : Locale(identifier: language)),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            end("On-device recognition is unavailable for this language.")
            return
        }
        guard AVCaptureDevice.default(for: .audio) != nil else {
            end("Connect a microphone to start dictation.")
            return
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            end("The microphone has no usable input format.")
            return
        }
        let buffer = SFSpeechAudioBufferRecognitionRequest()
        buffer.requiresOnDeviceRecognition = true
        buffer.shouldReportPartialResults = true
        buffer.taskHint = .dictation
        request = buffer
        input.installTap(onBus: 0, bufferSize: 1536, format: format) { [weak self] audio, _ in
            buffer.append(audio)
            guard let samples=audio.floatChannelData?[0], audio.frameLength>0 else { return }
            var sum: Float = 0
            for i in stride(from: 0, to: Int(audio.frameLength), by: 8) { sum += samples[i]*samples[i] }
            let level = min(1,Double(sqrt(sum*8/Float(audio.frameLength)))*7)
            DispatchQueue.main.async { if self?.session == id { self?.level = level } }
        }
        tapInstalled = true

        do {
            engine.prepare()
            try engine.start()
        } catch {
            end(error.localizedDescription)
            return
        }

        text = ""
        preparing = false
        recording = true
        status = "Listening on this Mac"
        task = recognizer.recognitionTask(with: buffer) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.session == id else { return }
                if let result { self.text = result.bestTranscription.formattedString }
                if result?.isFinal == true {
                    if self.heldSession == id {
                        self.stopInput()
                        self.recording = false
                        self.preparing = true
                        self.waitingForRelease = true
                        self.status = "Release the shortcut to finish"
                    } else {
                        self.complete()
                    }
                } else if let error, !self.waitingForRelease {
                    if self.finishing && !self.text.isEmpty { self.complete() }
                    else { if !self.text.isEmpty { self.onTranscript?(self.text) }; self.end(self.text.isEmpty ? error.localizedDescription : "Recording interrupted. Transcript saved.") }
                }
            }
        }
    }

    private func stop() {
        stopInput()
        recording = false
        preparing = true
        finishing = true
        status = "Finishing…"
        request?.endAudio()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.finishing else { return }
            self.complete()
        }
        stopTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: timeout)
    }

    private func complete() {
        if text.isEmpty { end("No speech detected"); return }
        onTranscript?(text)
        if shouldInsert {
            let inserted = originalField?.insert(text) == true
            end(inserted ? "Inserted in the original field" : "Transcript ready in Voice. Use Copy text to insert it.")
        } else {
            end("Transcript ready")
        }
    }

    func holdHandsFree() {
        heldSession = nil
        if waitingForRelease { complete() }
    }
    func cancel() { shortcutDown = false; end("Ready") }

    private func stopInput() {
        if tapInstalled {
            if engine.isRunning { engine.stop() }
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }

    private func end(_ message: String) {
        session = nil
        heldSession = nil
        waitingForRelease = false
        shouldInsert = false
        originalField = nil
        finishing = false
        stopTimeout?.cancel()
        stopTimeout = nil
        stopInput()
        task?.cancel()
        task = nil
        request = nil
        preparing = false
        recording = false
        level = 0
        status = message
    }
}
