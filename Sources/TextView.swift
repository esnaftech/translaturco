import SwiftUI

struct TextTranslateView: View {
    @EnvironmentObject var speaker: Speaker
    @EnvironmentObject var history: History
    @EnvironmentObject var router: Router

    @AppStorage("textFrom") private var from = Lang.tr
    @AppStorage("textTo") private var to = Lang.th
    @State private var input = ""
    @State private var current: Entry?
    @State private var note: String?
    @State private var onlyFavorites = false
    @FocusState private var focused: Bool

    private var past: [Entry] {
        history.entries.filter { (!onlyFavorites || $0.favorite) && $0.id != current?.id }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        LangPicker(lang: $from)
                        Spacer()
                        Button { swap(&from, &to) } label: { Image(systemName: "arrow.left.arrow.right") }
                            .buttonStyle(.borderless)
                        Spacer()
                        LangPicker(lang: $to)
                    }
                    .labelsHidden()
                    TextField("Yaz ya da yapıştır…", text: $input, axis: .vertical)
                        .lineLimit(3...8).font(.title3).focused($focused)
                    HStack {
                        Button("Yapıştır") { input = UIPasteboard.general.string ?? input }
                        Button("Sil") { input = ""; current = nil }
                        Spacer()
                        Button("Çevir") { translate() }
                            .buttonStyle(.borderedProminent)
                            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .buttonStyle(.borderless)
                    if let note { Text(note).font(.footnote).foregroundStyle(.orange) }
                }
                if let current {
                    Section { EntryCard(entry: current).id(current.id) }
                }
                Section {
                    Toggle("Yalnızca favoriler", isOn: $onlyFavorites)
                    ForEach(past) { entry in
                        EntryCard(entry: entry)
                            .swipeActions { Button("Sil", role: .destructive) { history.delete(entry.id) } }
                    }
                } header: {
                    HStack {
                        Text("Geçmiş")
                        Spacer()
                        Button("Temizle") { history.clear() }.font(.footnote)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Metin")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { consumeRequest() }
            .onChange(of: router.pendingText?.text) { consumeRequest() }
        }
    }

    private func consumeRequest() {
        guard let request = router.pendingText else { return }
        router.pendingText = nil
        input = request.text
        from = .tr
        to = request.to
        translate(speakResult: true)
    }

    private func translate(speakResult: Bool = false) {
        focused = false
        note = nil
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = from, target = to
        Task {
            do {
                let result = try await Translator.translate(text, from: source, to: target)
                let entry = Entry(source: text, target: result, from: source, to: target)
                current = entry
                history.add(entry)
                if speakResult { speaker.speak(result, target) }
            } catch {
                note = error.localizedDescription
            }
        }
    }
}
