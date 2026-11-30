import CoreImage
import UIKit

/// Covers: decoded images in memory, the downloaded files in a disk cache (Caches/Artwork), one request per
/// address at a time. Only the core's cover addresses reach here (YouTube's image hosts).
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private let memory = NSCache<NSURL, UIImage>()
    private let session: URLSession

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

    func cached(_ url: URL) -> UIImage? { memory.object(forKey: url as NSURL) }

    func image(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              let decoded = UIImage(data: data) else { return nil }
        let prepared = await decoded.byPreparingForDisplay() ?? decoded
        memory.setObject(prepared, forKey: url as NSURL)
        return prepared
    }
}

extension UIImage {
    /// The cover's average colour (Core Image's area average), for tinting the player.
    func averageColor() -> UIColor? {
        guard let input = CIImage(image: self) else { return nil }
        let parameters: [String: Any] = [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)]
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
