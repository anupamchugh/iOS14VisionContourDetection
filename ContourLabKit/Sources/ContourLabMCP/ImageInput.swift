import CoreGraphics
import Foundation
import ImageIO
import MCP
import UniformTypeIdentifiers

/// The picture a tool call names: a file path or base64 file bytes, decoded upright.
enum ImageInput {
    static func load(_ arguments: [String: Value]) throws -> CGImage {
        let path = arguments["image_path"]?.stringValue
        let base64 = arguments["image_base64"]?.stringValue
        switch (path, base64) {
        case (nil, nil):
            throw ToolError(.invalidArguments, "Give image_path or image_base64.")
        case (.some, .some):
            throw ToolError(.invalidArguments, "Give image_path or image_base64, not both.")
        case (let path?, nil):
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
                throw ToolError(.fileNotFound, "No file at \(path).")
            }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                throw ToolError(.unreadableImage, "\(path) is not a picture this Mac can read.")
            }
            return try decode(source, name: path)
        case (nil, let base64?):
            guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters), !data.isEmpty else {
                throw ToolError(.invalidBase64, "image_base64 is not valid base64.")
            }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                throw ToolError(.unreadableImage, "image_base64 is not a picture this Mac can read.")
            }
            return try decode(source, name: "image_base64")
        }
    }

    /// The first image at its full size with its EXIF orientation applied, so every tool sees the photo
    /// the way a person does.
    private static func decode(_ source: CGImageSource, name: String) throws -> CGImage {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height)
              ] as CFDictionary)
        else { throw ToolError(.unreadableImage, "\(name) is not a picture this Mac can read.") }
        return image
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
