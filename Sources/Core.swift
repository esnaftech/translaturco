import Foundation
import Combine
import Translation

enum Lang: String, CaseIterable, Identifiable, Codable {
    case tr, en, th

    var id: String { rawValue }
    var name: String {
        switch self {
        case .tr: return "Türkçe"
        case .en: return "İngilizce"
        case .th: return "Tayca"
        }
    }
    var flag: String {
        switch self {
        case .tr: return "🇹🇷"
        case .en: return "🇬🇧"
        case .th: return "🇹🇭"
        }
    }
    var language: Locale.Language { Locale.Language(identifier: rawValue) }
    var voiceCode: String {
        switch self {
        case .tr: return "tr-TR"
        case .en: return "en-US"
        case .th: return "th-TH"
        }
    }
}

struct TranslateError: LocalizedError {
    let from: Lang
    let to: Lang
    var errorDescription: String? {
        "\(from.name) → \(to.name) çeviri paketi hazır değil. Hazırlık sekmesinden indir."
    }
}

/// Apple'ın cihaz içi çevirisi. Paketler indirildikten sonra internet gerekmez.
enum Translator {
    static func translate(_ text: String, from: Lang, to: Lang) async throws -> String {
        try await translate([text], from: from, to: to).first ?? ""
    }

    static func translate(_ texts: [String], from: Lang, to: Lang) async throws -> [String] {
        if from == to || texts.isEmpty { return texts }
        let availability = LanguageAvailability()
        let status = await availability.status(from: from.language, to: to.language)
        switch status {
        case .installed:
            return try await run(texts, from: from, to: to)
        default:
            // Doğrudan paket yoksa İngilizce üzerinden çevir.
            guard from != .en, to != .en else { throw TranslateError(from: from, to: to) }
            let first = await availability.status(from: from.language, to: Lang.en.language)
            let second = await availability.status(from: Lang.en.language, to: to.language)
            guard first == .installed, second == .installed else { throw TranslateError(from: from, to: to) }
            let english = try await run(texts, from: from, to: .en)
            return try await run(english, from: .en, to: to)
        }
    }

    private static func run(_ texts: [String], from: Lang, to: Lang) async throws -> [String] {
        let session = TranslationSession(installedSource: from.language, target: to.language)
        var result: [String] = []
        for text in texts {
            result.append(try await session.translate(text).targetText)
        }
        return result
    }
}

enum Romanizer {
    /// Tayca metnin Latin harfleriyle yaklaşık okunuşu.
    static func latin(_ text: String) -> String? {
        guard text.unicodeScalars.contains(where: { (0x0E00...0x0E7F).contains(Int($0.value)) }) else { return nil }
        return text.applyingTransform(.toLatin, reverse: false)
    }
}

struct Entry: Identifiable, Codable, Equatable {
    var id = UUID()
    var source: String
    var target: String
    var from: Lang
    var to: Lang
    var date = Date()
    var favorite = false
}

@MainActor
final class History: ObservableObject {
    @Published private(set) var entries: [Entry] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(entries) {
                UserDefaults.standard.set(data, forKey: "history")
            }
        }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: "history"),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    func add(_ entry: Entry) {
        entries.insert(entry, at: 0)
        // Favoriler kalır, diğerleri son 200 ile sınırlı.
        var count = 0
        entries = entries.filter { e in
            if e.favorite { return true }
            count += 1
            return count <= 200
        }
    }

    func toggleFavorite(_ id: UUID) {
        if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].favorite.toggle() }
    }

    func delete(_ id: UUID) { entries.removeAll { $0.id == id } }

    func clear() { entries.removeAll { !$0.favorite } }
}
