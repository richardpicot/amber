import UIKit

/// Finds the most vivid colour in a photo, and how colourful the photo is overall, from a tiny copy of it.
/// Used by the experimental colour cards to fill each card with a key colour from its photos.
enum KeyColour {
    struct Analysis {
        /// How colourful the photo is, from 0 (grey) up: favours photos with lots of saturated, mid-bright colour.
        let colourfulness: CGFloat
        /// The average colour of the photo's strongest hue, or `nil` for a photo with no real colour.
        let colour: UIColor?
    }

    private static let side = 16
    private static let hueBuckets = 12

    static func analyse(_ image: UIImage) -> Analysis {
        guard let cgImage = image.cgImage else { return Analysis(colourfulness: 0, colour: nil) }
        // Draw into a 16 × 16 bitmap: plenty to judge colour, and cheap enough to run for many photos.
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return Analysis(colourfulness: 0, colour: nil) }

        // Group pixels by hue, weighting each by how saturated and bright it is, then keep the strongest hue.
        var weights = [CGFloat](repeating: 0, count: hueBuckets)
        var sums = [(r: CGFloat, g: CGFloat, b: CGFloat)](repeating: (0, 0, 0), count: hueBuckets)
        var total: CGFloat = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let r = CGFloat(pixels[index]) / 255, g = CGFloat(pixels[index + 1]) / 255, b = CGFloat(pixels[index + 2]) / 255
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
            UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
            // Near-black and washed-out pixels say little about a photo's colour.
            guard brightness > 0.15, saturation > 0.2 else { continue }
            let weight = saturation * brightness
            let bucket = min(hueBuckets - 1, Int(hue * CGFloat(hueBuckets)))
            weights[bucket] += weight
            sums[bucket].r += r * weight
            sums[bucket].g += g * weight
            sums[bucket].b += b * weight
            total += weight
        }
        let colourfulness = total / CGFloat(side * side)
        guard let strongest = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[strongest] > 0 else {
            return Analysis(colourfulness: colourfulness, colour: nil)
        }
        let weight = weights[strongest]
        let colour = UIColor(red: sums[strongest].r / weight, green: sums[strongest].g / weight, blue: sums[strongest].b / weight, alpha: 1)
        return Analysis(colourfulness: colourfulness, colour: colour)
    }

    /// A card surface from a key colour: rich but deep enough that white text on it stays readable.
    /// Photos with no real colour get a warm charcoal.
    static func surface(from colour: UIColor?) -> UIColor {
        guard let colour else { return UIColor(red: 0.24, green: 0.23, blue: 0.22, alpha: 1) }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        colour.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return UIColor(hue: hue, saturation: min(max(saturation, 0.4), 0.8), brightness: min(max(brightness, 0.35), 0.55), alpha: 1)
    }
}
