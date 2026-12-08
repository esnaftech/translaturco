import SwiftUI

/// Karşılıklı konuşma: kendi dilinde bas-konuş, çeviri sesli okunur.
struct ConversationView: View {
    @EnvironmentObject var speech: SpeechEngine
    @EnvironmentObject var speaker: Speaker
    @EnvironmentObject var history: History
    @EnvironmentObject var router: Router
    @StateObject private var recorder = Recorder()

    @AppStorage("myLang") private var mine = Lang.tr
    @AppStorage("theirLang") private var theirs = Lang.th
    @AppStorage("autoSpeak") private var autoSpeak = true

    private enum Side { case mine, theirs, command }
    @State private var active: Side?
    @State private var messages: [Entry] = []
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SpeechStatusBanner()
                HStack {
                    LangPicker(lang: $mine)
                    Image(systemName: "arrow.left.arrow.right")
                    LangPicker(lang: $theirs)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if messages.isEmpty {
                                Text("Aşağıdaki düğmeye bas ve konuş. Susunca otomatik çevrilir.\n\nSesli komut için 🎙 simgesine bas: “kamerayı aç”, “dinlemeye başla”, “tekrar et”, “Tayca çevir: hesap lütfen”.")
                                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(30)
                            }
                            ForEach(messages) { EntryCard(entry: $0).id($0.id) }
                        }
                        .padding(.horizontal)
                    }
                    .onChange(of: messages.count) {
                        if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                if busy { ProgressView().padding(6) }
                if let note { Text(note).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
                if recorder.isRecording { ProgressView(value: Double(recorder.level)).padding(.horizontal) }
                HStack(spacing: 12) {
                    talkButton(.theirs, theirs, color: .blue)
                    talkButton(.mine, mine, color: .red)
                }
                .padding()
            }
            .navigationTitle("Translaturco")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { toggle(.command) } label: {
                        Image(systemName: active == .command && recorder.isRecording ? "waveform" : "mic.circle")
                    }
                    .disabled(speech.state != .ready)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { autoSpeak.toggle() } label: {
                        Image(systemName: autoSpeak ? "speaker.wave.2.fill" : "speaker.slash")
                    }
                }
            }
            .onDisappear { recorder.stop(deliver: false) }
        }
    }

    private func talkButton(_ side: Side, _ lang: Lang, color: Color) -> some View {
        let recording = recorder.isRecording && active == side
        return Button { toggle(side) } label: {
            VStack(spacing: 6) {
                Image(systemName: recording ? "stop.fill" : "mic.fill").font(.largeTitle)
                Text("\(lang.flag) \(buttonTitle(lang))").font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 110)
            .background(recording ? Color.orange : color, in: RoundedRectangle(cornerRadius: 22))
            .foregroundStyle(.white)
        }
        .disabled(speech.state != .ready || busy)
    }

    private func buttonTitle(_ lang: Lang) -> String {
        switch lang {
        case .tr: return "Konuş"
        case .en: return "Speak"
        case .th: return "พูด"
        }
    }

    private func toggle(_ side: Side) {
        if recorder.isRecording {
            let same = active == side
            recorder.stop(deliver: same)
            if same { return }
        }
        note = nil
        active = side
        Task {
            let started = await recorder.start(continuous: false) { samples in
                Task { @MainActor in await handle(samples, side: side) }
            }
            if !started { note = "Mikrofon açılamadı. Ayarlar'dan mikrofon iznini kontrol et." }
        }
    }

    private func handle(_ samples: [Float], side: Side) async {
        busy = true
        defer { busy = false }
        do {
            if side == .command {
                let (text, _) = try await speech.transcribe(samples, language: .tr)
                run(command: text)
                return
            }
            let from = side == .mine ? mine : theirs
            let to = side == .mine ? theirs : mine
            let (text, _) = try await speech.transcribe(samples, language: from)
            guard !text.isEmpty else { note = "Anlaşılamadı, tekrar dene."; return }
            let result = try await Translator.translate(text, from: from, to: to)
            add(Entry(source: text, target: result, from: from, to: to))
        } catch {
            note = error.localizedDescription
        }
    }

    private func add(_ entry: Entry) {
        messages.append(entry)
        history.add(entry)
        if autoSpeak { speaker.speak(entry.target, entry.to) }
    }

    private func run(command raw: String) {
        let locale = Locale(identifier: "tr_TR")
        let text = raw.lowercased(with: locale).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        // "Tayca çevir: hesap lütfen"
        if let range = raw.range(of: "çevir", options: .caseInsensitive, locale: locale) {
            let head = raw[..<range.lowerBound].lowercased(with: locale)
            let body = raw[range.upperBound...].trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            let target: Lang = head.contains("ingiliz") ? .en : head.contains("türk") ? .tr : theirs
            if !body.isEmpty {
                router.pendingText = (body, target)
                router.tab = .text
                return
            }
        }
        if has("kamera") { router.tab = .camera }
        else if has("dinle") { router.startListening = true; router.tab = .listen }
        else if has("rehber", "kalıp") { router.tab = .phrases }
        else if has("metin", "yazı") { router.tab = .text }
        else if has("tekrar") {
            if let last = messages.last { speaker.speak(last.target, last.to) }
        } else if has("yavaş") {
            if let last = messages.last { speaker.speak(last.target, last.to, slow: true) }
        } else if has("temizle", "sil") { messages = [] }
        else if has("ingilizce") { theirs = .en }
        else if has("tayca") { theirs = .th }
        else { note = "Komut anlaşılamadı: “\(raw)”" }
    }
}

/// Sürekli dinleme: ortamdaki konuşmayı cümle cümle çevirir.
struct ListenView: View {
    @EnvironmentObject var speech: SpeechEngine
    @EnvironmentObject var speaker: Speaker
    @EnvironmentObject var history: History
    @EnvironmentObject var router: Router
    @StateObject private var recorder = Recorder()

    /// "auto" ya da dil kodu.
    @AppStorage("listenFrom") private var from = "th"
    @AppStorage("listenTo") private var to = Lang.tr
    @AppStorage("listenSpeak") private var speak = false

    @State private var lines: [Entry] = []
    @State private var queue: [[Float]] = []
    @State private var working = false
    @State private var note: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SpeechStatusBanner()
                HStack {
                    Picker("Kaynak", selection: $from) {
                        Text("🌐 Otomatik").tag("auto")
                        ForEach(Lang.allCases) { Text("\($0.flag) \($0.name)").tag($0.rawValue) }
                    }
                    Image(systemName: "arrow.right")
                    LangPicker(lang: $to)
                }
                Toggle("Çeviriyi sesli oku (kulaklıkla önerilir)", isOn: $speak)
                    .font(.footnote).padding(.horizontal)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(lines) { EntryCard(entry: $0).id($0.id) }
                        }
                        .padding()
                    }
                    .onChange(of: lines.count) {
                        if let last = lines.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                if working { ProgressView().padding(4) }
                if let note { Text(note).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
                if recorder.isRecording { ProgressView(value: Double(recorder.level)).padding(.horizontal) }
                Button { recorder.isRecording ? stop() : start() } label: {
                    Label(recorder.isRecording ? "Durdur" : "Dinlemeye Başla",
                          systemImage: recorder.isRecording ? "stop.fill" : "ear")
                        .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.borderedProminent)
                .disabled(speech.state != .ready)
                .padding()
            }
            .navigationTitle("Dinle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Temizle") { lines = [] } }
            .onAppear { consumeRequest() }
            .onChange(of: router.startListening) { consumeRequest() }
            .onChange(of: speech.state) { consumeRequest() }
            .onDisappear { stop() }
        }
    }

    private func consumeRequest() {
        guard router.startListening, speech.state == .ready else { return }
        router.startListening = false
        start()
    }

    private func start() {
        note = nil
        Task {
            let started = await recorder.start(continuous: true) { samples in
                Task { @MainActor in
                    queue.append(samples)
                    await drain()
                }
            }
            if started { UIApplication.shared.isIdleTimerDisabled = true }
            else { note = "Mikrofon açılamadı. Ayarlar'dan mikrofon iznini kontrol et." }
        }
    }

    private func stop() {
        recorder.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func drain() async {
        guard !working else { return }
        working = true
        defer { working = false }
        while !queue.isEmpty {
            let samples = queue.removeFirst()
            do {
                let (text, lang) = try await speech.transcribe(samples, language: Lang(rawValue: from))
                guard !text.isEmpty else { continue }
                let result = try await Translator.translate(text, from: lang, to: to)
                let entry = Entry(source: text, target: result, from: lang, to: to)
                lines.append(entry)
                history.add(entry)
                if speak {
                    recorder.setMuted(true)
                    speaker.speak(result, to) { recorder.setMuted(false) }
                }
            } catch {
                note = error.localizedDescription
            }
        }
    }
}
