// Creates dated copies of Apple's stock simulator photos for repeatable, multi-year UI tests.
// Never runs in the app or against a real photo library.
import Foundation
import ImageIO
import UniformTypeIdentifiers
let sourceFolder = URL(fileURLWithPath: CommandLine.arguments[1])
let destinationFolder = URL(fileURLWithPath: CommandLine.arguments[2])
let originals = try FileManager.default.contentsOfDirectory(at: sourceFolder, includingPropertiesForKeys: nil).filter { $0.pathExtension.lowercased() == "jpg" }.sorted { $0.path < $1.path }
guard !originals.isEmpty else { fatalError("The input folder must contain simulator JPEG photos.") }
for index in 0..<72 {
    let source = CGImageSourceCreateWithURL(originals[index % originals.count] as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    let output = destinationFolder.appendingPathComponent("memory-\(index).jpg")
    let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    let year = 2026 - index / 18
    let month = 10 - (index % 18) / 6
    let day = 24 - index % 6
    let date = String(format: "%04d:%02d:%02d 12:00:00", year, month, day)
    let metadata: [CFString: Any] = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: date, kCGImagePropertyExifDateTimeDigitized: date], kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: date], kCGImageDestinationLossyCompressionQuality: 0.9]
    CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
    CGImageDestinationFinalize(destination)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
    let timestamp = formatter.date(from: date)!
    try FileManager.default.setAttributes([.creationDate: timestamp, .modificationDate: timestamp], ofItemAtPath: output.path)
}
