import SwiftUI

struct Phrase: Identifiable {
    let tr: String
    let th: String
    /// Türkçe okunuşa yakın yazım.
    let say: String
    let en: String
    var id: String { tr }

    init(_ tr: String, _ th: String, _ say: String, _ en: String) {
        self.tr = tr
        self.th = th
        self.say = say
        self.en = en
    }
}

// Erkek konuşmacı "khrap", kadın konuşmacı "kha" ile bitirir; cümleler buna göre ayarlanır.
private let phrasebook: [(String, [Phrase])] = [
    ("Temel", [
        Phrase("Merhaba", "สวัสดี", "sa-vat-dii", "Hello"),
        Phrase("Teşekkür ederim", "ขอบคุณ", "khop-khun", "Thank you"),
        Phrase("Özür dilerim", "ขอโทษ", "khoo-thoot", "Sorry"),
        Phrase("Evet", "ใช่", "çay", "Yes"),
        Phrase("Hayır", "ไม่ใช่", "may çay", "No"),
        Phrase("Sorun değil", "ไม่เป็นไร", "may pen ray", "No problem"),
        Phrase("Anlamıyorum", "ไม่เข้าใจ", "may khao cay", "I don't understand"),
        Phrase("İngilizce biliyor musunuz?", "พูดภาษาอังกฤษได้ไหม", "puut pa-saa ang-grit day may", "Do you speak English?"),
    ]),
    ("Yemek", [
        Phrase("Hesap lütfen", "เก็บเงินด้วย", "kep ngön duay", "The bill, please"),
        Phrase("Acı olmasın", "ไม่เผ็ด", "may phet", "Not spicy"),
        Phrase("Domuz eti yemiyorum", "ไม่กินหมู", "may kin muu", "I don't eat pork"),
        Phrase("İçinde domuz eti var mı?", "ใส่หมูไหม", "say muu may", "Does it contain pork?"),
        Phrase("Alkol kullanmıyorum", "ไม่ดื่มแอลกอฮอล์", "may düüm alkohol", "I don't drink alcohol"),
        Phrase("Fıstık alerjim var", "แพ้ถั่ว", "phee thua", "I'm allergic to nuts"),
        Phrase("Bir şişe su", "น้ำเปล่าหนึ่งขวด", "naam plaao nüng khuat", "A bottle of water"),
        Phrase("Buzsuz olsun", "ไม่ใส่น้ำแข็ง", "may say naam kheng", "No ice"),
        Phrase("Çok lezzetli", "อร่อยมาก", "a-roy maak", "Very tasty"),
    ]),
    ("Alışveriş", [
        Phrase("Bu ne kadar?", "อันนี้เท่าไหร่", "an nii thao-ray", "How much is this?"),
        Phrase("Çok pahalı", "แพงไป", "pheeng pay", "Too expensive"),
        Phrase("İndirim olur mu?", "ลดได้ไหม", "lot day may", "Can you give a discount?"),
        Phrase("Kart geçiyor mu?", "จ่ายด้วยบัตรได้ไหม", "caay duay bat day may", "Can I pay by card?"),
        Phrase("Sadece bakıyorum", "ดูเฉยๆ", "duu çöy çöy", "Just looking"),
    ]),
    ("Ulaşım", [
        Phrase("Tuvalet nerede?", "ห้องน้ำอยู่ที่ไหน", "hong naam yuu thii nay", "Where is the toilet?"),
        Phrase("Buraya gitmek istiyorum", "อยากไปที่นี่", "yaak pay thii nii", "I want to go here"),
        Phrase("Taksimetreyi açar mısınız?", "เปิดมิเตอร์ได้ไหม", "pööt mitöö day may", "Can you use the meter?"),
        Phrase("Burada durun", "จอดตรงนี้", "coot trong nii", "Stop here"),
        Phrase("Havaalanı", "สนามบิน", "sa-naam bin", "Airport"),
        Phrase("Otel", "โรงแรม", "roong reem", "Hotel"),
    ]),
    ("Acil", [
        Phrase("İmdat!", "ช่วยด้วย", "çuay duay", "Help!"),
        Phrase("Doktora ihtiyacım var", "ต้องการหมอ", "tong kaan moo", "I need a doctor"),
        Phrase("Hastane nerede?", "โรงพยาบาลอยู่ที่ไหน", "roong pha-yaa-baan yuu thii nay", "Where is the hospital?"),
        Phrase("Polisi arayın", "ช่วยเรียกตำรวจ", "çuay riak tam-ruat", "Call the police"),
        Phrase("Pasaportumu kaybettim", "ทำพาสปอร์ตหาย", "tham paasport haay", "I lost my passport"),
        Phrase("Eczane nerede?", "ร้านขายยาอยู่ที่ไหน", "raan khaay yaa yuu thii nay", "Where is the pharmacy?"),
    ]),
]

struct PhrasebookView: View {
    @EnvironmentObject var speaker: Speaker
    @State private var search = ""
    @State private var big: String?

    private var sections: [(String, [Phrase])] {
        if search.isEmpty { return phrasebook }
        return phrasebook.compactMap { title, list in
            let found = list.filter { $0.tr.localizedStandardContains(search) || $0.en.localizedStandardContains(search) }
            return found.isEmpty ? nil : (title, found)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(sections, id: \.0) { title, list in
                    Section(title) {
                        ForEach(list) { row($0) }
                    }
                }
                if search.isEmpty {
                    Section("Acil numaralar (Tayland)") {
                        Link("🚓 Turist polisi: 1155", destination: URL(string: "tel:1155")!)
                        Link("🚑 Ambulans: 1669", destination: URL(string: "tel:1669")!)
                        Link("👮 Polis: 191", destination: URL(string: "tel:191")!)
                    }
                }
            }
            .searchable(text: $search, prompt: "Ara")
            .navigationTitle("Rehber")
            .fullScreenCover(isPresented: Binding(get: { big != nil }, set: { if !$0 { big = nil } })) {
                BigTextView(text: big ?? "")
            }
        }
    }

    private func row(_ phrase: Phrase) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(phrase.tr).font(.headline)
                Text(phrase.th).font(.title3)
                Text(phrase.say).font(.callout).italic().foregroundStyle(.secondary)
                Text(phrase.en).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Button { speaker.speak(phrase.th, .th) } label: { Image(systemName: "speaker.wave.2.fill") }
            Button { big = phrase.th } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
        }
        .buttonStyle(.borderless)
    }
}
