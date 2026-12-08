import Vision
import Translation
import Foundation

// Derleme makinesinde Apple'ın dil desteğini kontrol eder (bilgi amaçlı).
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
let ocr = (try? request.supportedRecognitionLanguages()) ?? []
print("OCR dilleri: \(ocr)")
let availability = LanguageAvailability()
for (a, b) in [("tr", "en"), ("tr", "th"), ("th", "tr"), ("en", "th"), ("th", "en"), ("en", "tr")] {
    let s = await availability.status(from: .init(identifier: a), to: .init(identifier: b))
    print("Çeviri \(a)->\(b): \(s)")
}
