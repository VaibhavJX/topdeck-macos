import AppKit
import ScreenCaptureKit
import Speech
import SwiftUI

private final class InterviewAudio: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "local.topdeck.interview.audio")
    let onFailure: (String) -> Void
    private var request: SFSpeechAudioBufferRecognitionRequest?

    init(onFailure: @escaping (String) -> Void) { self.onFailure = onFailure }

    func use(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        queue.sync {
            request?.endAudio()
            request = next
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, buffer.isValid, buffer.dataReadiness == .ready else { return }
        request?.appendAudioSampleBuffer(buffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onFailure(error.localizedDescription)
    }
}

@MainActor
final class InterviewSession: ObservableObject {
    enum State { case idle, starting, listening }

    @Published private(set) var state = State.idle
    @Published var transcript = ""
    @Published private(set) var partial = ""
    @Published private(set) var message = ""
    @Published private(set) var practiceQuestion = ""
    let coach = Assistant()
    private var generation = UUID()
    private var stream: SCStream?
    private var audio: InterviewAudio?
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var segment = UUID()

    func start() {
        guard state == .idle else { return }
        let id = UUID()
        generation = id
        state = .starting
        message = ""
        Task {
            var authorization = SFSpeechRecognizer.authorizationStatus()
            if authorization == .notDetermined {
                authorization = await withCheckedContinuation { result in
                    SFSpeechRecognizer.requestAuthorization { result.resume(returning: $0) }
                }
            }
            guard generation == id else { return }
            guard authorization == .authorized else {
                finish("Allow Speech Recognition for Topdeck in Privacy & Security to transcribe audio.")
                return
            }
            guard let speech = SFSpeechRecognizer(locale: .current),
                  speech.isAvailable, speech.supportsOnDeviceRecognition else {
                finish("On-device speech recognition is unavailable for the current language.")
                return
            }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                guard generation == id else { return }
                guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() })
                        ?? content.displays.first else {
                    finish("Connect a display to capture audio playing on this Mac.")
                    return
                }
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let config = SCStreamConfiguration()
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
                config.channelCount = 1
                config.sampleRate = 16000
                let output = InterviewAudio { [weak self] error in
                    Task { @MainActor in
                        guard let self, self.generation == id else { return }
                        self.finish(error)
                    }
                }
                let capture = SCStream(filter: filter, configuration: config, delegate: output)
                try capture.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
                audio = output
                recognizer = speech
                recognize(id)
                try await capture.startCapture()
                guard generation == id else { try? await capture.stopCapture(); return }
                stream = capture
                state = .listening
            } catch {
                guard generation == id else { return }
                let failure = error as NSError
                let detail = failure.domain == SCStreamErrorDomain && failure.code == SCStreamError.Code.userDeclined.rawValue
                    ? "Allow Topdeck in Privacy & Security → Screen & System Audio Recording, then reopen the app."
                    : error.localizedDescription
                finish(detail)
            }
        }
    }

    private func recognize(_ id: UUID) {
        guard let recognizer, let audio, generation == id else { return }
        let current = UUID()
        segment = current
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        audio.use(request)
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.generation == id, self.segment == current else { return }
                if let result { self.partial = result.bestTranscription.formattedString }
                if let error { self.finish(error.localizedDescription); return }
                if result?.isFinal == true {
                    self.commitPartial()
                    self.recognize(id)
                }
            }
        }
    }

    private func commitPartial() {
        let text = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { transcript += (transcript.isEmpty ? "" : "\n") + text }
        partial = ""
    }

    private func finish(_ notice: String) {
        generation = UUID()
        segment = UUID()
        commitPartial()
        audio?.use(nil)
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
        audio = nil
        state = .idle
        message = notice
    }

    func stop() {
        if state != .idle { finish("") }
    }

    func prepareAnswer() {
        let text = [transcript, partial].filter { !$0.isEmpty }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if coach.availability == nil {
            practiceQuestion = ""
            coach.ask("Suggest three concise talking points for the latest interview question in the transcript below. Avoid inventing personal experience.\n\n" + String(text.suffix(4000)))
        } else {
            practiceQuestion = text.split(separator: "\n").last.map(String.init) ?? text
        }
    }

    func clear() {
        transcript = ""
        practiceQuestion = ""
        coach.clear()
    }

    static func practiceSteps(for question: String) -> [String] {
        let text = question.lowercased()
        if ["tell me about a time", "an example", "a challenge", "a conflict"].contains(where: text.contains) {
            return ["Set the scene and name your responsibility.", "Explain the specific action you took.",
                    "Describe the result and what you learned."]
        }
        if ["design", "architect", "scale", "build"].contains(where: text.contains) {
            return ["Clarify the users, expected load, and constraints.", "Sketch the simplest design that meets those needs.",
                    "Pick one bottleneck and explain how you would test it."]
        }
        if ["debug", "diagnose", "investigate", "troubleshoot"].contains(where: text.contains) {
            return ["Describe the symptom and its impact.", "Name your first hypothesis and the evidence you would check.",
                    "Explain how you would verify the fix."]
        }
        return ["Answer the question in one sentence.", "Support that answer with one specific example.",
                "Explain the tradeoff or lesson you would carry forward."]
    }
}

struct InterviewPage: View {
    @ObservedObject var session: InterviewSession
    @ObservedObject private var coach: Assistant
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight

    init(session: InterviewSession) {
        self.session = session
        coach = session.coach
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.title2)
                    .foregroundStyle(session.state == .listening ? Color.red : theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Interview").font(.headline)
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(session.state == .idle ? "Start listening" : session.state == .starting ? "Cancel" : "Stop listening") {
                    if session.state == .idle { session.start() } else { session.stop() }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(12).deckCardSurface()
            if !session.message.isEmpty { Text(session.message).font(.callout).foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 8) {
                Text("Transcript").font(.callout.weight(.semibold))
                if session.state == .idle {
                    TextField("Type or paste an interview question", text: $session.transcript, axis: .vertical)
                        .lineLimit(2...6).textFieldStyle(.plain)
                } else {
                    let live = [session.transcript, session.partial].filter { !$0.isEmpty }.joined(separator: "\n")
                    Text(live.isEmpty ? "Waiting for speech…" : live)
                        .font(.callout).textSelection(.enabled)
                }
                HStack {
                    Button(coach.availability == nil ? "Suggest talking points" : "Make practice outline") {
                        session.prepareAnswer()
                    }
                    .disabled(!coach.pending.isEmpty ||
                        (session.transcript + session.partial).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !coach.pending.isEmpty { ProgressView().controlSize(.small) }
                    Spacer()
                    if session.state == .idle && !session.transcript.isEmpty {
                        Button("Clear") { session.clear() }
                    }
                }
                if let reason = coach.availability { Text(reason).font(.caption).foregroundStyle(.secondary) }
                if !coach.error.isEmpty { Text(coach.error).font(.callout).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12).deckCardSurface()
            if !session.practiceQuestion.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Practice outline", systemImage: "list.bullet").font(.callout.weight(.semibold)).foregroundStyle(theme.accent)
                    Text(session.practiceQuestion).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    ForEach(InterviewSession.practiceSteps(for: session.practiceQuestion), id: \.self) { step in
                        Text("•  " + step).font(.callout).textSelection(.enabled)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12).deckCardSurface()
            } else if let answer = coach.exchanges.last {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Talking points", systemImage: "text.bubble").font(.callout.weight(.semibold)).foregroundStyle(theme.accent)
                    Text(answer.answer).font(.callout).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(12).deckCardSurface()
            }
        }
    }

    private var status: String {
        switch session.state {
        case .idle: return "Transcribe audio playing on your Mac."
        case .starting: return "Preparing on-device transcription…"
        case .listening: return "Listening to Mac audio · close the notch to stop"
        }
    }
}
