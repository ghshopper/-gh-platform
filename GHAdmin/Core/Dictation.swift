import AVFoundation
import Speech
import SwiftUI

/// Live speech-to-text for the assistant (Arabic, Gulf accent first).
@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var text = ""

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var prefix = ""

    private static func recognizer() -> SFSpeechRecognizer? {
        for id in ["ar-OM", "ar-SA", "ar-AE", "ar"] {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.isAvailable { return r }
        }
        return SFSpeechRecognizer()
    }

    /// Starts listening; what is heard is added after `current`.
    func start(after current: String) async {
        guard !listening else { return }
        let auth = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard auth == .authorized else { toast("اسمح للتطبيق بالتعرف على الكلام من الإعدادات", error: true); return }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else { toast("اسمح للتطبيق باستخدام المايك من الإعدادات", error: true); return }
        guard let rec = Self.recognizer() else { toast("التعرف على الكلام مب متوفر الحين", error: true); return }

        prefix = current.trimmingCharacters(in: .whitespacesAndNewlines)
        text = current
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = false }
            request = req
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in
                req.append(buf)
            }
            engine.prepare()
            try engine.start()
            listening = true
            task = rec.recognitionTask(with: req) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        let heard = result.bestTranscription.formattedString
                        self.text = self.prefix.isEmpty ? heard : self.prefix + " " + heard
                        if result.isFinal { self.stop() }
                    }
                    if error != nil { self.stop() }
                }
            }
        } catch {
            stop()
            toast("ما قدرت أشغّل المايك", error: true)
        }
    }

    func stop() {
        guard listening || task != nil else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
