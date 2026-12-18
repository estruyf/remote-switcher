import CoreGraphics

/// Spots remotes whose screen changed between two preview captures, so a remote
/// that's hidden behind another can say "something happened here".
///
/// Each capture is shrunk to a 64×36 grayscale grid. A remote counts as active
/// when more than 1% of the cells changed noticeably: enough for new text, a
/// dialog or a finished build; too little for a blinking cursor or a spinner.
/// The window's toolbar and the remote's menu bar (with its clock) are left out.
final class ActivityDetector {
    private static let columns = 64, rows = 36
    private static let cellThreshold = 24          // of 255 grey levels
    private static let changedShare = 0.01         // of all cells
    private static let topSkip = 0.08              // toolbar plus the remote's menu bar

    private var previous: [String: (width: Int, height: Int, cells: [UInt8])] = [:]

    /// Names whose screens changed since their previous capture. A capture of a
    /// different size (the window was resized) only sets a new baseline.
    func changed(in images: [String: CGImage]) -> Set<String> {
        var result = Set<String>()
        for (name, image) in images {
            guard let cells = Self.cells(of: image) else { continue }
            if let last = previous[name], last.width == image.width, last.height == image.height {
                var changedCells = 0
                for index in cells.indices where abs(Int(cells[index]) - Int(last.cells[index])) > Self.cellThreshold {
                    changedCells += 1
                }
                if Double(changedCells) / Double(cells.count) > Self.changedShare { result.insert(name) }
            }
            previous[name] = (image.width, image.height, cells)
        }
        for name in Array(previous.keys) where images[name] == nil { previous[name] = nil }
        return result
    }

    private static func cells(of image: CGImage) -> [UInt8]? {
        let skip = Int(Double(image.height) * topSkip)
        guard let body = image.cropping(to: CGRect(x: 0, y: skip, width: image.width, height: image.height - skip)) else {
            return nil
        }
        var cells = [UInt8](repeating: 0, count: columns * rows)
        let drawn = cells.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
                                          bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(body, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return drawn ? cells : nil
    }
}
