import CoreImage
import UIKit

/// Covers: decoded images in memory, the downloaded files in a disk cache (Caches/Artwork), the best of a few
/// addresses (a large YouTube still may not exist). Video stills from i.ytimg.com are cropped to a square: their
/// 16:9 picture sits in a 4:3 frame with black bars, which would look like a badly cut cover. Only the core's cover
/// addresses reach here (YouTube's image hosts).
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    /// Decoded covers by address and decoded size (a row's small copy never stands in for the player's large one).
    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession
    /// How many pictures are on their way: the screenshot run waits until there are none.
    private let countLock = NSLock()
    private var loading = 0

    var isIdle: Bool {
        countLock.lock()
        defer { countLock.unlock() }
        return loading == 0
    }

    private func count(_ by: Int) {
        countLock.lock()
        loading += by
        countLock.unlock()
    }

    private init() {
        memory.countLimit = 400
        let configuration = URLSessionConfiguration.default
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Artwork", isDirectory: true)
        configuration.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024, directory: folder)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        configuration.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: configuration)
    }

    private func key(_ url: URL, _ maxPixels: CGFloat?) -> NSString { "\(url.absoluteString)|\(Int(maxPixels ?? 0))" as NSString }
    func cached(_ url: URL, maxPixels: CGFloat? = nil) -> UIImage? { memory.object(forKey: key(url, maxPixels)) }
    func cached(_ candidates: [URL], maxPixels: CGFloat? = nil) -> UIImage? { candidates.lazy.compactMap { self.cached($0, maxPixels: maxPixels) }.first }

    /// The first of `candidates` that loads, decoded at no more than `maxPixels` on its long side (a row's cover
    /// is not decoded at full size, which keeps scrolling smooth and memory low).
    func image(_ candidates: [URL], maxPixels: CGFloat? = nil) async -> UIImage? {
        if let hit = cached(candidates, maxPixels: maxPixels) { return hit }
        for url in candidates {
            if let image = await image(url, maxPixels: maxPixels) { return image }
        }
        return nil
    }

    /// Loads covers a list is about to show, at low priority.
    func prefetch(_ candidates: [URL], maxPixels: CGFloat) {
        guard let first = candidates.first, cached(first, maxPixels: maxPixels) == nil else { return }
        Task.detached(priority: .low) { _ = await self.image(candidates, maxPixels: maxPixels) }
    }

    func image(_ url: URL, maxPixels: CGFloat? = nil) async -> UIImage? {
        if let hit = cached(url, maxPixels: maxPixels) { return hit }
        count(1)
        defer { count(-1) }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              var decoded = UIImage(data: data) else { return nil }
        if url.host == "i.ytimg.com" {
            // YouTube answers a missing maxres still with a 120×90 grey picture: take the next address.
            if url.path.contains("maxresdefault"), decoded.size.width < 200 { return nil }
            decoded = decoded.squareFromVideoStill()
        }
        let longest = max(decoded.size.width, decoded.size.height) * decoded.scale
        let prepared: UIImage
        if let maxPixels, longest > maxPixels * 1.25 {
            let factor = maxPixels / longest
            let size = CGSize(width: decoded.size.width * decoded.scale * factor, height: decoded.size.height * decoded.scale * factor)
            prepared = await decoded.byPreparingThumbnail(ofSize: size) ?? decoded
        } else {
            prepared = await decoded.byPreparingForDisplay() ?? decoded
        }
        memory.setObject(prepared, forKey: key(url, maxPixels))
        return prepared
    }
}

extension UIImage {
    /// The centre square of a video still: a 4:3 frame holds a 16:9 picture between black bars, a 16:9 frame is
    /// the picture itself.
    func squareFromVideoStill() -> UIImage {
        guard let cg = cgImage else { return self }
        let width = CGFloat(cg.width), height = CGFloat(cg.height)
        guard width > height * 1.05 else { return self }
        let ratio = width / height
        let pictureHeight = abs(ratio - 4.0 / 3.0) < 0.08 ? width * 9 / 16 : height
        let side = min(width, pictureHeight).rounded(.down)
        let rect = CGRect(x: ((width - side) / 2).rounded(.down), y: ((height - side) / 2).rounded(.down), width: side, height: side)
        guard let cropped = cg.cropping(to: rect) else { return self }
        return UIImage(cgImage: cropped, scale: scale, orientation: imageOrientation)
    }

    /// The cover's average colour (Core Image's area average), for tinting the player.
    func averageColor() -> UIColor? { average(in: nil) }

    /// Three colours for the ambient background: the top left, the centre and the bottom right of the cover.
    func palette() -> [UIColor] {
        guard let input = CIImage(image: self) else { return [] }
        let extent = input.extent
        let half = CGSize(width: extent.width / 2, height: extent.height / 2)
        let regions = [
            CGRect(origin: CGPoint(x: extent.minX, y: extent.midY), size: half),
            CGRect(x: extent.midX - half.width / 2, y: extent.midY - half.height / 2, width: half.width, height: half.height),
            CGRect(origin: CGPoint(x: extent.midX, y: extent.minY), size: half),
        ]
        return regions.compactMap { average(in: $0) }
    }

    private func average(in region: CGRect?) -> UIColor? {
        guard let input = CIImage(image: self) else { return nil }
        let parameters: [String: Any] = [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: region ?? input.extent)]
        guard let output = CIFilter(name: "CIAreaAverage", parameters: parameters)?.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        context.render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}

extension UIColor {
    /// A version of the colour that white text stays readable on: not too bright, not too grey.
    func playerBackground(darker: Bool) -> UIColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return self }
        let base = min(max(brightness, 0.32), 0.62)
        return UIColor(hue: hue, saturation: min(saturation * 1.1, 0.85), brightness: darker ? base * 0.45 : base, alpha: 1)
    }
}
