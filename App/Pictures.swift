import ImageIO
import SwiftUI

/// En bild i chatten: antingen en som Max nyss valde eller en som ligger på servern.
struct Photo: Identifiable, Hashable, Sendable {
    let id: String
    /// Bilden själv, om den valdes på telefonen.
    var data: Data?
    /// Adressen på servern, eller namnet som servern gav bilden när den laddades upp.
    var file: String?

    init(picked data: Data) {
        id = UUID().uuidString
        self.data = data
    }

    init(file: String) {
        id = file
        self.file = file
    }

    /// Krymper bilden och sparar om den som JPEG. Då följer inte platsen där den togs med.
    static func prepare(_ data: Data) async -> Photo? {
        await Task.detached(priority: .userInitiated) {
            decode(data, side: 2048)?.jpegData(compressionQuality: 0.85).map { Photo(picked: $0) }
        }.value
    }

    static func decode(_ data: Data, side: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// Hämtar bilder och minns dem så länge det finns plats.
@MainActor
final class Pictures {
    static let shared = Pictures()
    private let cache = NSCache<NSString, UIImage>()

    private init() { cache.totalCostLimit = 120 * 1024 * 1024 }

    private var downloads: [String: Task<UIImage, Error>] = [:]

    private func key(_ photo: Photo, full: Bool) -> String {
        (full ? "stor-" : "liten-") + photo.id
    }

    func ready(_ photo: Photo, full: Bool) -> UIImage? {
        cache.object(forKey: key(photo, full: full) as NSString)
    }

    func clear() {
        for task in downloads.values { task.cancel() }
        downloads.removeAll()
        cache.removeAllObjects()
    }

    func load(_ photo: Photo, from server: Server?, full: Bool) async throws -> UIImage {
        if let image = ready(photo, full: full) { return image }
        let name = key(photo, full: full)
        if let other = downloads[name] { return try await other.value }
        let task = Task<UIImage, Error> {
            let data: Data
            if let picked = photo.data {
                data = picked
            } else if let file = photo.file, file.hasPrefix("demo/"),
                      let url = Bundle.main.url(forResource: String(file.dropFirst(5)), withExtension: "webp") {
                data = try await Task.detached { try Data(contentsOf: url) }.value
            } else if let file = photo.file, let server {
                data = try await server.file(file)
            } else {
                throw ServerError.missing
            }
            try Task.checkCancellation()
            let decoded = await Task.detached(priority: .userInitiated) {
                Photo.decode(data, side: full ? 2400 : 800)
            }.value
            try Task.checkCancellation()
            guard let decoded else { throw ServerError.missing }
            cache.setObject(decoded, forKey: name as NSString, cost: Int(decoded.size.width * decoded.size.height) * 4)
            return decoded
        }
        downloads[name] = task
        defer { if downloads[name] == task { downloads[name] = nil } }
        return try await task.value
    }
}

/// Bilden, eller vad som är fel om den inte går att visa.
struct PhotoView<Content: View>: View {
    let photo: Photo
    let server: Server?
    var full = false
    @ViewBuilder let content: (UIImage) -> Content
    @State private var image: UIImage?
    @State private var problem: String?
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if let shown = image ?? Pictures.shared.ready(photo, full: full) {
                content(shown)
            } else if let problem {
                VStack(spacing: 6) {
                    Text(problem).font(.footnote).multilineTextAlignment(.center)
                    Button("Försök igen") { attempt += 1 }.font(.footnote.weight(.semibold))
                }
                .padding(12)
                .foregroundStyle(Color.hint)
            } else {
                ProgressView().tint(Color.hint)
            }
        }
        .task(id: attempt) {
            problem = nil
            do {
                image = try await Pictures.shared.load(photo, from: server, full: full)
            } catch ServerError.missing {
                problem = photo.file?.hasPrefix("/api/files/code/") == true
                    ? "Förhandsvisningen finns inte kvar."
                    : "Bilden finns inte kvar. Butlern sparar bilder i en vecka."
            } catch {
                if !Task.isCancelled { problem = "Bilden gick inte att hämta." }
            }
        }
    }
}

/// Bilderna som en liten hög, lite på sned. Ett tryck visar dem i helskärm.
struct PhotoPile: View {
    let photos: [Photo]
    let server: Server?
    var mine = false
    var portrait = false
    @State private var open: Photo?
    @Namespace private var zoom

    private static let shown = 3
    private static let tilt: [Double] = [-3, 3.5, -1.5]
    private static let across: [CGFloat] = [0, 142, 66]
    private static let down: [CGFloat] = [4, 34, 78]
    private var several: Bool { photos.count > 1 }
    private var card: CGSize {
        if several { return CGSize(width: 204, height: 176) }
        return portrait ? CGSize(width: 166, height: 290) : CGSize(width: 262, height: 190)
    }
    private var height: CGFloat { several ? card.height + (photos.count > 2 ? 86 : 42) : card.height }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(photos.prefix(Self.shown).enumerated()), id: \.element.id) { index, photo in
                face(photo, index)
                    .matchedTransitionSource(id: photo.id, in: zoom)
                    .rotationEffect(.degrees(several ? Self.tilt[index] : mine ? 1.2 : -1.2))
                    .offset(x: several ? Self.across[index] : 0, y: several ? Self.down[index] : 0)
            }
        }
        .frame(width: several ? 346 : card.width, height: height, alignment: .topLeading)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .fullScreenCover(item: $open) { photo in
            Gallery(photos: photos, server: server, shown: photo.id)
                .navigationTransition(.zoom(sourceID: photo.id, in: zoom))
        }
    }

    private func face(_ photo: Photo, _ index: Int) -> some View {
        PhotoView(photo: photo, server: server) { image in
            Button { open = photo } label: {
                Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .contentShape(.rect)
            }
            .buttonStyle(Press())
            .accessibilityLabel("Bild \(index + 1) av \(photos.count)")
        }
        .frame(width: card.width - 8, height: card.height - 8)
        .clipShape(.rect(cornerRadius: 18))
        .overlay {
            if index == Self.shown - 1, photos.count > Self.shown {
                Text("+\(photos.count - Self.shown)")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.4), in: .rect(cornerRadius: 18))
                    .allowsHitTesting(false)
            }
        }
        .padding(4)
        .background(Color(red: 0.93, green: 0.95, blue: 0.97), in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
        .contentShape(.rect(cornerRadius: 22))
    }
}

/// Helskärm: bläddra i sidled, nyp för att zooma, dra neråt för att stänga.
struct Gallery: View {
    let photos: [Photo]
    let server: Server?
    @State var shown: Photo.ID
    @State private var share: (id: Photo.ID, image: UIImage)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TabView(selection: $shown) {
            ForEach(photos) { photo in
                PhotoView(photo: photo, server: server, full: true) { image in
                    ZoomImage(image: image)
                        .onChange(of: shown, initial: true) {
                            if shown == photo.id { share = (photo.id, image) }
                        }
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .tag(photo.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .automatic : .never))
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) {
            HStack {
                Button("Stäng", systemImage: "xmark") { dismiss() }
                    .labelStyle(Sign())
                    .accessibilityLabel("Stäng")
                Spacer()
                if let share, share.id == shown {
                    let image = share.image
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("Bild från Butlern", image: Image(uiImage: image))) {
                        Label("Dela", systemImage: "square.and.arrow.up")
                    }
                    .labelStyle(Sign())
                    .accessibilityLabel("Dela")
                }
            }
            .buttonStyle(Press())
            .padding(.horizontal, 16)
        }
    }

    private struct Sign: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.icon
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.ink)
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.88), in: .circle)
                .contentShape(.circle)
        }
    }
}

private struct ZoomImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> Scroll { Scroll(image) }
    func updateUIView(_ view: Scroll, context: Context) { view.picture.image = image }

    final class Scroll: UIScrollView, UIScrollViewDelegate {
        let picture = UIImageView()

        init(_ image: UIImage) {
            super.init(frame: .zero)
            picture.image = image
            picture.contentMode = .scaleAspectFit
            addSubview(picture)
            delegate = self
            maximumZoomScale = 5
            showsVerticalScrollIndicator = false
            showsHorizontalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            let double = UITapGestureRecognizer(target: self, action: #selector(tapped))
            double.numberOfTapsRequired = 2
            addGestureRecognizer(double)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard zoomScale == 1, picture.frame.size != bounds.size else { return }
            picture.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 { return setZoomScale(1, animated: true) }
            let point = tap.location(in: picture)
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}

/// Bilderna som väntar på att skickas, ovanför skrivfältet.
struct WaitingPhotos: View {
    let photos: [Photo]
    let remove: (Photo) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(photos) { photo in
                PhotoView(photo: photo, server: nil) { image in
                    Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                }
                .frame(width: 68, height: 86)
                .clipShape(.rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white, lineWidth: 1.5) }
                .overlay(alignment: .topTrailing) {
                    Button { remove(photo) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.ink, in: .circle)
                            .padding(8)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Ta bort bilden")
                    .offset(x: 12, y: -12)
                }
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    static var exists: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    let taken: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95) { parent.taken(data) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
