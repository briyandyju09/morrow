import AVFoundation
import Combine
import Foundation
import Speech

/// Tap to talk for "Cut in". On-device recognition when the phone supports it; otherwise Apple's free speech
/// service. Hack Club AI has no speech-to-text, and this needs no key.
@MainActor
final class Listener: ObservableObject {
    @Published var listening = false
    @Published var partial = ""

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    /// Returns an error message to show, or nil once it's listening.
    func start() async -> String? {
        guard !listening else { return nil }
        let mic = await withCheckedContinuation { c in AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) } }
        guard mic else { return "Morrow needs the microphone to hear your question. Settings › Morrow › Microphone." }
        let auth = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard auth == .authorized, let recognizer, recognizer.isAvailable else {
            return "Speech recognition isn't available right now."
        }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
            try s.setActive(true)
        } catch { return "The microphone is busy." }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in req.append(buf) }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); return "Couldn't start the microphone." }
        partial = ""
        request = req
        task = recognizer.recognitionTask(with: req) { [weak self] res, _ in
            guard let text = res?.bestTranscription.formattedString else { return }
            Task { @MainActor in self?.partial = text }
        }
        listening = true
        return nil
    }

    /// Stop and return what was heard (waits briefly for the final words).
    func stop() async -> String {
        guard listening else { return "" }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        try? await Task.sleep(nanoseconds: 700_000_000)
        task?.cancel()
        task = nil; request = nil
        listening = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        return partial.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
