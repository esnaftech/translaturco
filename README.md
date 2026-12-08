# Translaturco

Türkçe, İngilizce ve Tayca için internetsiz çeviri uygulaması (iPhone, iOS 26+).

| Sekme | Ne yapar |
|---|---|
| Konuşma | Bas konuş; susunca çevirir ve sesli okur. Sol üstteki mikrofon: sesli komut. |
| Metin | Yazılı çeviri, geçmiş, favoriler. |
| Kamera | Tabela/menü yazısının üstüne çeviriyi bindirir; dondurma, galeriden fotoğraf, el feneri. |
| Dinle | Ortamdaki konuşmayı cümle cümle çevirir. |
| Rehber | Hazır Tayca cümleler, okunuşları, acil numaralar. |
| Hazırlık | İnternetsiz kullanım için eksikleri gösterir ve indirir. |

Sesli komutlar: “kamerayı aç”, “dinlemeye başla”, “rehberi aç”, “tekrar et”, “yavaş söyle”,
“temizle”, “İngilizce”, “Tayca”, “Tayca çevir: hesap lütfen”.

## Derleme (Windows)

1. GitHub'da boş bir repo aç ve bu klasörü `main` dalına yükle.
2. **Actions → Build IPA** bitince `Translaturco-ipa` dosyasını indir ve zip'i aç.
   Ses modeli (~630 MB) derleme sırasında uygulamanın içine gömülür.
3. **Sideloadly** ile iPhone'a yükle.
4. iPhone: **Ayarlar → Genel → VPN ve Aygıt Yönetimi → Güven**.
   Gerekirse **Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu** açılır.

## ⚠️ Tayland'a gitmeden

- **Ücretsiz Apple ID ile yüklenen uygulama 7 gün sonra açılmaz.** Seyahat uzunsa yanında
  bilgisayarı götür (yeniden yükle), ya da ücretli Apple Developer hesabı (1 yıl geçerli) kullan.
  Yola çıkmadan hemen önce yüklemek süreyi en iyi kullanır.
- Wi-Fi'da **Hazırlık** sekmesindeki her satırı ✅ yap.
- Uygulamayı en az bir kez “Ses tanıma: Hazır” olana kadar açık tut.
- Uçak modunda hepsini dene.

## Sınırlar

- Makine çevirisi ve ses tanıma hata yapabilir; Tayca ↔ Türkçe'de İngilizce kadar iyi olmayabilir.
- Kamera, el yazısı ve süslü Tayca yazı tiplerinde zorlanır.
- Gürültülü ortamda telefonu konuşana yaklaştır.
