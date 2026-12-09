import AppKit
import ImageIO

/// 仅用于卡片预览；打开、粘贴和 Quick Look 继续使用原始文件。
enum PreviewImageDecoder {
    // 卡片的最大显示尺寸按最高常用屏幕倍率预留，不依赖当前所在显示器。
    private static let maxPixelSize = Int(UIConstants.Card.size * 3)

    static func thumbnail(at url: URL) -> (image: NSImage, cost: Int)? {
        makeThumbnail(CGImageSourceCreateWithURL(url as CFURL, sourceOptions))
    }

    static func thumbnail(from data: Data) -> (image: NSImage, cost: Int)? {
        makeThumbnail(CGImageSourceCreateWithData(data as CFData, sourceOptions))
    }

    private static var sourceOptions: CFDictionary {
        [kCGImageSourceShouldCache: false] as CFDictionary
    }

    private static func makeThumbnail(_ source: CGImageSource?) -> (image: NSImage, cost: Int)? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let source, let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return (NSImage(cgImage: bitmap, size: .zero), bitmap.bytesPerRow * bitmap.height)
    }
}
