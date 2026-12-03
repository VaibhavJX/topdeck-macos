import AVFoundation
import FoundationModels

@MainActor
final class Assistant: ObservableObject {
    struct Exchange: Identifiable {
        let id = UUID()
        let question: String
        let answer: String
    }

    @Published private(set) var exchanges: [Exchange] = []
    @Published private(set) var pending = ""
    @Published private(set) var error = ""
    @Published var speakReplies = false
    private var request: Task<Void, Never>?
    private var sessionObject: Any?
    private let speaker = AVSpeechSynthesizer()
    private var requestID: UUID?

    var availability: String? {
        guard #available(macOS 26.0, *) else { return "The on-device assistant requires macOS 26." }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in System Settings to use on-device answers."
        case .unavailable(.deviceNotEligible):
            return "Apple Intelligence is unavailable on this Mac."
        case .unavailable(.modelNotReady):
            return "The Apple Intelligence model is still downloading."
        @unknown default:
            return "The on-device model is unavailable."
        }
    }

    func ask(_ question: String) {
        let prompt = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, pending.isEmpty else { return }
        guard #available(macOS 26.0, *), availability == nil else {
            error = availability ?? "The on-device model is unavailable."
            return
        }
        let session = (sessionObject as? LanguageModelSession) ?? LanguageModelSession(
            instructions: "You are a concise desktop assistant. Answer directly. You have no access to apps or files.")
        sessionObject = session
        speaker.stopSpeaking(at: .immediate)
        pending = prompt
        error = ""
        let id = UUID()
        requestID = id
        request = Task {
            do {
                let result = try await session.respond(to: prompt)
                guard requestID == id else { return }
                exchanges.append(Exchange(question: prompt, answer: result.content))
                if speakReplies { speaker.speak(AVSpeechUtterance(string: result.content)) }
            } catch {
                guard requestID == id else { return }
                self.error = error.localizedDescription
                sessionObject = nil
            }
            if requestID == id { pending = ""; requestID = nil; request = nil }
        }
    }

    func clear() {
        requestID = nil
        request?.cancel()
        request = nil
        speaker.stopSpeaking(at: .immediate)
        sessionObject = nil
        exchanges = []
        pending = ""
        error = ""
    }

    func stopSpeaking() { speaker.stopSpeaking(at: .immediate) }
}
