import AVFoundation
import Combine
import WhisperKit

/// Cihaz içi ses tanıma (uygulamaya gömülü Whisper modeli).
@MainActor
final class SpeechEngine: ObservableObject {
    enum State: Equatable { case loading, ready, failed(String) }

    @Published private(set) var state: State = .loading
    private var kit: WhisperKit?

    func load() async {
        if kit != nil { return }
        state = .loading
        guard let folder = Bundle.main.url(forResource: "WhisperModel", withExtension: nil) else {
            state = .failed("Ses modeli uygulamada bulunamadı.")
            return
        }
        do {
            let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: folder,
                                          verbose: false, prewarm: true, load: true, download: false)
            kit = try await WhisperKit(config)
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// `language` nil ise dil otomatik bulunur (Türkçe, İngilizce, Tayca).
    func transcribe(_ samples: [Float], language: Lang?, fallback: Lang = .th) async throws -> (String, Lang) {
        guard let kit else { return ("", language ?? fallback) }
        var lang = language ?? fallback
        if language == nil {
            let detected = try await kit.detectLangauge(audioArray: samples) // kütüphanedeki yazım böyle
            lang = Lang(rawValue: detected.language) ?? fallback
        }
        let options = DecodingOptions(task: .transcribe, language: lang.rawValue, usePrefillPrompt: true,
                                      detectLanguage: false, skipSpecialTokens: true, withoutTimestamps: true)
        let results = try await kit.transcribe(audioArray: samples, decodeOptions: options)
        let text = results.map(\.text).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, lang)
    }
}

/// Mikrofonu 16 kHz tek kanala çevirir, sessizlikte cümleyi bitirir.
/// Tüm değişken durum `queue` üzerinde tutulur.
final class Recorder: ObservableObject {
    @MainActor @Published private(set) var isRecording = false
    @MainActor @Published private(set) var level: Float = 0

    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "recorder")
    private var buffer: [Float] = []
    private var noise: Float = 0.004
    private var silent = 0.0
    private var voiced = 0.0
    private var continuous = false
    private var muted = false
    private var onSegment: (([Float]) -> Void)?

    /// continuous: her cümleden sonra dinlemeye devam eder.
    @MainActor
    func start(continuous: Bool, onSegment: @escaping @Sendable ([Float]) -> Void) async -> Bool {
        stop(deliver: false)
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        do {
            try AudioSession.activate()
            let input = engine.inputNode
            let inFormat = input.outputFormat(forBus: 0)
            guard inFormat.sampleRate > 0,
                  let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000,
                                                channels: 1, interleaved: false),
                  let converter = AVAudioConverter(from: inFormat, to: outFormat) else { return false }
            queue.sync {
                self.reset()
                self.muted = false
                self.continuous = continuous
                self.onSegment = onSegment
            }
            input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { [weak self] pcm, _ in
                let capacity = AVAudioFrameCount(Double(pcm.frameLength) * 16000 / inFormat.sampleRate) + 32
                guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
                var fed = false
                converter.convert(to: out, error: nil) { _, status in
                    if fed { status.pointee = .noDataNow; return nil }
                    fed = true
                    status.pointee = .haveData
                    return pcm
                }
                guard let data = out.floatChannelData, out.frameLength > 0 else { return }
                let chunk = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
                self?.queue.async { self?.process(chunk) }
            }
            engine.prepare()
            try engine.start()
            isRecording = true
            return true
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            return false
        }
    }

    @MainActor
    func stop(deliver: Bool = true) {
        guard isRecording else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRecording = false
        level = 0
        queue.async {
            if deliver { self.flush() }
            self.reset()
            self.onSegment = nil
        }
    }

    /// Uygulama kendi sesli okumasını duymasın.
    func setMuted(_ value: Bool) {
        queue.async {
            self.muted = value
            self.reset()
        }
    }

    private func reset() {
        buffer = []
        silent = 0
        voiced = 0
    }

    private func flush() {
        if voiced > 0.3 { onSegment?(buffer) }
        reset()
    }

    private func process(_ chunk: [Float]) {
        guard onSegment != nil, !muted else { return }
        let rms = (chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)).squareRoot()
        let duration = Double(chunk.count) / 16000
        let speaking = rms > max(noise * 3, 0.01)
        if speaking {
            voiced += duration
            silent = 0
        } else {
            silent += duration
            noise = min(noise * 0.95 + rms * 0.05, 0.05)
        }
        buffer.append(contentsOf: chunk)
        // Konuşma başlamadan önce yalnızca son yarım saniyeyi tut.
        if voiced == 0, buffer.count > 8000 { buffer.removeFirst(buffer.count - 8000) }

        let finished = (voiced > 0.3 && silent > 1.1) || buffer.count > 16000 * 25
        if finished {
            let done = !continuous
            flush()
            if done {
                onSegment = nil
                Task { @MainActor in self.stop(deliver: false) }
            }
        }
        let shown = min(rms * 12, 1)
        Task { @MainActor in if self.isRecording { self.level = shown } }
    }
}

enum AudioSession {
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try session.setActive(true)
    }
}

/// Sesli okuma (iOS'un cihazdaki sesleri).
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var completion: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    static func hasVoice(_ lang: Lang) -> Bool {
        AVSpeechSynthesisVoice.speechVoices().contains { $0.language == lang.voiceCode }
    }

    func speak(_ text: String, _ lang: Lang, slow: Bool = false, then: (() -> Void)? = nil) {
        synth.stopSpeaking(at: .immediate)
        finish()
        guard !text.isEmpty else { then?(); return }
        try? AudioSession.activate()
        completion = then
        let utterance = AVSpeechUtterance(string: text)
        // Varsa en kaliteli sesi seç.
        utterance.voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == lang.voiceCode }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: lang.voiceCode)
        let saved = UserDefaults.standard.object(forKey: "rate") as? Double ?? 1.0
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(slow ? 0.6 : saved)
        synth.speak(utterance)
    }

    private func finish() {
        let done = completion
        completion = nil
        done?()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            if !self.synth.isSpeaking { self.finish() }
        }
    }
}
