import SwiftUI

enum Screen: Hashable { case talk, text, camera, listen, phrases, setup }

@MainActor
final class Router: ObservableObject {
    @Published var tab: Screen = .talk
    /// Sesli komutla başka sekmeye iletilen istekler.
    @Published var startListening = false
    @Published var pendingText: (text: String, to: Lang)?
}

@main
struct TranslaturcoApp: App {
    @StateObject private var speech = SpeechEngine()
    @StateObject private var speaker = Speaker()
    @StateObject private var history = History()
    @StateObject private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(speech)
                .environmentObject(speaker)
                .environmentObject(history)
                .environmentObject(router)
                .task { await speech.load() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var router: Router

    var body: some View {
        TabView(selection: $router.tab) {
            ConversationView()
                .tabItem { Label("Konuşma", systemImage: "bubble.left.and.bubble.right.fill") }.tag(Screen.talk)
            TextTranslateView()
                .tabItem { Label("Metin", systemImage: "character.bubble") }.tag(Screen.text)
            CameraTranslateView()
                .tabItem { Label("Kamera", systemImage: "camera.viewfinder") }.tag(Screen.camera)
            ListenView()
                .tabItem { Label("Dinle", systemImage: "ear") }.tag(Screen.listen)
            PhrasebookView()
                .tabItem { Label("Rehber", systemImage: "book") }.tag(Screen.phrases)
            SetupView()
                .tabItem { Label("Hazırlık", systemImage: "checklist") }.tag(Screen.setup)
        }
        .tint(.red)
    }
}

struct LangPicker: View {
    @Binding var lang: Lang

    var body: some View {
        Picker("Dil", selection: $lang) {
            ForEach(Lang.allCases) { Text("\($0.flag) \($0.name)").tag($0) }
        }
        .pickerStyle(.menu)
    }
}

/// Karşıdakine göstermek için tam ekran büyük yazı.
struct BigTextView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 56, weight: .semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(24)
                .padding(.top, 60)
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.largeTitle) }
                .padding()
        }
    }
}

struct EntryCard: View {
    let entry: Entry
    @EnvironmentObject var speaker: Speaker
    @EnvironmentObject var history: History
    @State private var big = false

    private var isFavorite: Bool { history.entries.first { $0.id == entry.id }?.favorite ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(entry.from.flag) \(entry.source)").foregroundStyle(.secondary)
            Text("\(entry.to.flag) \(entry.target)").font(.title2.weight(.semibold))
            if let latin = Romanizer.latin(entry.to == .th ? entry.target : entry.source) {
                Text(latin).font(.callout).italic().foregroundStyle(.secondary)
            }
            HStack(spacing: 24) {
                Button { speaker.speak(entry.target, entry.to) } label: { Image(systemName: "speaker.wave.2.fill") }
                Button { speaker.speak(entry.target, entry.to, slow: true) } label: { Image(systemName: "tortoise.fill") }
                Button { big = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                Button { UIPasteboard.general.string = entry.target } label: { Image(systemName: "doc.on.doc") }
                Button { history.toggleFavorite(entry.id) } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                }
            }
            .buttonStyle(.borderless)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
        .fullScreenCover(isPresented: $big) { BigTextView(text: entry.target) }
    }
}

struct SpeechStatusBanner: View {
    @EnvironmentObject var speech: SpeechEngine

    var body: some View {
        switch speech.state {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Ses modeli yükleniyor… (ilk açılışta birkaç dakika sürebilir)").font(.footnote)
            }
            .padding(8)
        case .failed(let message):
            Text(message).font(.footnote).foregroundStyle(.red).padding(8)
        case .ready:
            EmptyView()
        }
    }
}
