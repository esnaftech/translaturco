import SwiftUI
import Translation
import Vision

/// Yola çıkmadan önce her şeyin internetsiz hazır olduğunu gösterir.
struct SetupView: View {
    @EnvironmentObject var speech: SpeechEngine
    @EnvironmentObject var speaker: Speaker
    @Environment(\.scenePhase) private var phase

    private struct Pair: Identifiable, Equatable {
        let from: Lang
        let to: Lang
        var id: String { from.rawValue + to.rawValue }
    }

    // İndirme dil başına olduğundan her paket tek yönden istenir; ters yön de hazır olur.
    private let pairs = [Pair(from: .tr, to: .en), Pair(from: .th, to: .en), Pair(from: .tr, to: .th)]

    @State private var status: [String: LanguageAvailability.Status] = [:]
    @State private var download: TranslationSession.Configuration?
    @State private var note: String?
    @State private var ocrLanguages: [String] = []
    @AppStorage("rate") private var rate = 1.0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Wi-Fi varken bu listedeki her satırı ✅ yap. Sonra telefonu uçak moduna alıp Konuşma, Metin ve Kamera'yı bir kez dene.")
                        .font(.callout)
                }
                Section("Çeviri paketleri") {
                    ForEach(pairs) { pair in
                        HStack {
                            mark(status[pair.id] == .installed)
                            Text("\(pair.from.name) ↔ \(pair.to.name)")
                            Spacer()
                            switch status[pair.id] {
                            case .supported:
                                Button("İndir") { request(pair) }.buttonStyle(.borderedProminent)
                            case .unsupported:
                                Text("İngilizce üzerinden").font(.footnote).foregroundStyle(.secondary)
                            default:
                                EmptyView()
                            }
                        }
                    }
                    if let note { Text(note).font(.footnote).foregroundStyle(.orange) }
                }
                Section("Ses tanıma (uygulamanın içinde)") {
                    HStack {
                        mark(speech.state == .ready)
                        switch speech.state {
                        case .ready: Text("Hazır")
                        case .loading: Text("Hazırlanıyor… uygulamayı açık tut")
                        case .failed(let message): Text(message)
                        }
                    }
                    if case .failed = speech.state {
                        Button("Tekrar dene") { Task { await speech.load() } }
                    }
                }
                Section {
                    ForEach(Lang.allCases) { lang in
                        HStack {
                            mark(Speaker.hasVoice(lang))
                            Text("\(lang.flag) \(lang.name) sesi")
                            Spacer()
                            Button("Dene") {
                                speaker.speak(lang == .tr ? "Merhaba" : lang == .en ? "Hello" : "สวัสดี", lang)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("Okuma hızı")
                        Slider(value: $rate, in: 0.6...1.3)
                    }
                } header: {
                    Text("Sesli okuma")
                } footer: {
                    Text("Daha doğal ses için: Ayarlar → Erişilebilirlik → Oku ve Seslendir → Sesler. Her dilden “Geliştirilmiş” sesi indir.")
                }
                Section("Kamerayla yazı okuma") {
                    ForEach(Lang.allCases) { lang in
                        HStack {
                            mark(ocrLanguages.contains(lang.voiceCode))
                            Text("\(lang.flag) \(lang.name)")
                        }
                    }
                }
            }
            .navigationTitle("Hazırlık")
            .task { await refresh() }
            .onChange(of: phase) { Task { await refresh() } }
            .translationTask(download) { session in
                do {
                    try await session.prepareTranslation()
                    note = nil
                } catch {
                    note = "İndirilemedi: \(error.localizedDescription)"
                }
                await refresh()
            }
        }
    }

    private func mark(_ ok: Bool) -> some View {
        Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle")
            .foregroundStyle(ok ? .green : .orange)
    }

    private func request(_ pair: Pair) {
        let next = TranslationSession.Configuration(source: pair.from.language, target: pair.to.language)
        if download?.source == next.source, download?.target == next.target {
            download?.invalidate()
        } else {
            download = next
        }
    }

    private func refresh() async {
        let availability = LanguageAvailability()
        for pair in pairs {
            status[pair.id] = await availability.status(from: pair.from.language, to: pair.to.language)
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        ocrLanguages = (try? request.supportedRecognitionLanguages()) ?? []
    }
}
