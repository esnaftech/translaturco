import SwiftUI
import AVFoundation
import Vision
import PhotosUI

struct TextBlock: Identifiable {
    let id = UUID()
    let text: String
    /// Vision koordinatı: 0–1 arası, başlangıç sol altta.
    let box: CGRect
}

enum OCR {
    static func read(_ image: CGImage, lang: Lang) -> [TextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = lang == .en ? ["en-US"] : [lang.voiceCode, "en-US"]
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let top = observation.topCandidates(1).first, top.confidence > 0.25 else { return nil }
            return TextBlock(text: top.string, box: observation.boundingBox)
        }
    }
}

final class Camera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera")
    private let context = CIContext()
    private var device: AVCaptureDevice?
    private var last = Date.distantPast
    /// Her ~0,7 saniyede bir kare verir; `done` çağrılana kadar yenisi gelmez.
    var onFrame: (@Sendable (CGImage, @escaping @Sendable () -> Void) -> Void)?
    private var busy = false

    func start() {
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else { return }
            queue.async {
                if self.session.inputs.isEmpty { self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    func torch(_ on: Bool) {
        guard let device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    private func configure() {
        // Çoklu lensli sanal kamera: yakın yazıda otomatik makroya geçer.
        let found = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        guard let found, let input = try? AVCaptureDeviceInput(device: found) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1920x1080
        if session.canAddInput(input) { session.addInput(input) }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        // Üçlü kamerada 2.0 = ana lens (1×).
        if found.deviceType == .builtInTripleCamera, (try? found.lockForConfiguration()) != nil {
            found.videoZoomFactor = 2
            found.unlockForConfiguration()
        }
        device = found
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !busy, Date().timeIntervalSince(last) > 0.7,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer), let onFrame else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        guard let cg = context.createCGImage(image, from: image.extent) else { return }
        busy = true
        onFrame(cg) { [weak self] in
            self?.queue.async {
                self?.busy = false
                self?.last = Date()
            }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        let layer = view.layer as! AVCaptureVideoPreviewLayer
        layer.session = session
        layer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

@MainActor
final class CameraModel: ObservableObject {
    @Published var blocks: [TextBlock] = []
    @Published var translations: [String: String] = [:]
    @Published var imageSize = CGSize(width: 1080, height: 1920)
    @Published var frozen: UIImage?
    @Published var error: String?

    let camera = Camera()
    var from = Lang.th
    var to = Lang.tr
    private var latest: CGImage?
    private var generation = 0

    init() {
        camera.onFrame = { [weak self] image, done in
            Task { @MainActor in
                guard let self else { return done() }
                if self.frozen == nil { await self.process(image) }
                done()
            }
        }
    }

    func process(_ image: CGImage) async {
        latest = image
        let started = generation
        let lang = from, target = to
        let found = await Task.detached { OCR.read(image, lang: lang) }.value
        guard started == generation else { return }
        imageSize = CGSize(width: image.width, height: image.height)
        blocks = found
        let missing = Array(Set(found.map(\.text).filter { translations[$0] == nil }))
        guard !missing.isEmpty else { return }
        do {
            let results = try await Translator.translate(missing, from: lang, to: target)
            guard started == generation else { return }
            for (source, result) in zip(missing, results) { translations[source] = result }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Dil değişince ya da görüntü bırakılınca eski sonuçları at.
    func reset() {
        generation += 1
        blocks = []
        translations = [:]
        error = nil
    }

    func freeze() {
        guard let latest else { return }
        generation += 1
        frozen = UIImage(cgImage: latest)
        Task { await process(latest) }
    }

    func show(_ image: UIImage) {
        // EXIF yönünü piksellere işle.
        let scale = min(1, 3000 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        reset()
        frozen = upright
        if let cg = upright.cgImage { Task { await process(cg) } }
    }

    func resume() {
        reset()
        frozen = nil
    }
}

struct CameraTranslateView: View {
    @EnvironmentObject var speaker: Speaker
    @StateObject private var model = CameraModel()
    @AppStorage("cameraFrom") private var from = Lang.th
    @AppStorage("cameraTo") private var to = Lang.tr
    @State private var torch = false
    @State private var picked: PhotosPickerItem?
    @State private var showList = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                LangPicker(lang: $from)
                Image(systemName: "arrow.right")
                LangPicker(lang: $to)
            }
            GeometryReader { geo in
                ZStack {
                    if let frozen = model.frozen {
                        Image(uiImage: frozen).resizable().scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        CameraPreview(session: model.camera.session)
                    }
                    ForEach(model.blocks) { block in
                        if let text = model.translations[block.text] {
                            overlay(text, block: block, in: geo.size)
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
            .background(.black)
            if let error = model.error {
                Text(error).font(.footnote).foregroundStyle(.orange).padding(6)
            }
            HStack(spacing: 36) {
                PhotosPicker(selection: $picked, matching: .images) { Image(systemName: "photo") }
                Button {
                    torch.toggle()
                    model.camera.torch(torch)
                } label: { Image(systemName: torch ? "flashlight.on.fill" : "flashlight.off.fill") }
                Button { model.frozen == nil ? model.freeze() : model.resume() } label: {
                    Image(systemName: model.frozen == nil ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 48))
                }
                Button { showList = true } label: { Image(systemName: "list.bullet") }
                    .disabled(model.blocks.isEmpty)
            }
            .font(.title2)
            .padding(.vertical, 8)
        }
        .onAppear {
            model.from = from
            model.to = to
            model.camera.start()
        }
        .onDisappear {
            torch = false
            model.camera.torch(false)
            model.camera.stop()
        }
        .onChange(of: from) { restart() }
        .onChange(of: to) { restart() }
        .onChange(of: picked) {
            guard let picked else { return }
            Task {
                if let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    model.show(image)
                }
                self.picked = nil
            }
        }
        .sheet(isPresented: $showList) { list }
    }

    private func restart() {
        model.from = from
        model.to = to
        let still = model.frozen
        model.reset()
        if let cg = still?.cgImage { Task { await model.process(cg) } }
    }

    /// Canlı görüntü ekranı doldurur (fill), donmuş görüntü sığdırılır (fit).
    private func overlay(_ text: String, block: TextBlock, in view: CGSize) -> some View {
        let sx = view.width / model.imageSize.width
        let sy = view.height / model.imageSize.height
        let scale = model.frozen == nil ? max(sx, sy) : min(sx, sy)
        let width = model.imageSize.width * scale
        let height = model.imageSize.height * scale
        let box = block.box
        let w = box.width * width
        let h = box.height * height
        let x = (view.width - width) / 2 + box.midX * width
        let y = (view.height - height) / 2 + (1 - box.midY) * height
        return Text(text)
            .font(.system(size: max(11, min(h * 0.75, 34)), weight: .semibold))
            .minimumScaleFactor(0.4)
            .lineLimit(2)
            .foregroundStyle(.white)
            .padding(.horizontal, 3)
            .frame(width: max(w, 60), height: max(h, 16))
            .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 4))
            .position(x: x, y: y)
            .onTapGesture { speaker.speak(block.text, from) }
    }

    private var list: some View {
        NavigationStack {
            List(model.blocks) { block in
                VStack(alignment: .leading, spacing: 4) {
                    Text(block.text).foregroundStyle(.secondary)
                    if let latin = Romanizer.latin(block.text) { Text(latin).font(.footnote).italic() }
                    Text(model.translations[block.text] ?? "…").font(.title3)
                }
                .textSelection(.enabled)
                .onTapGesture { speaker.speak(block.text, from) }
            }
            .navigationTitle("Bulunan yazılar")
            .toolbar {
                Button("Tümünü kopyala") {
                    UIPasteboard.general.string = model.blocks
                        .map { "\($0.text) = \(model.translations[$0.text] ?? "")" }
                        .joined(separator: "\n")
                }
            }
        }
    }
}
