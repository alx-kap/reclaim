import AVFoundation
import Foundation
import ImageIO

extension AttachmentFacts {
    /// Reads size, orientation-corrected dimensions, duration and capture date from an
    /// attachment file. Opens the file read-only; never touches anything else in Messages.
    public static func read(path: String, kind: AttachmentRecord.Kind, messageDate: Date?,
                            timeZone: TimeZone = .current) async -> AttachmentFacts? {
        let url = URL(fileURLWithPath: path)
        guard let bytes = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value else { return nil }
        switch kind {
        case .image:
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
            var w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
            var h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
            if let o = props[kCGImagePropertyOrientation] as? Int, o >= 5 { swap(&w, &h) }
            let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let (date, zoned) = exifDate(exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
                                         offset: exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String,
                                         timeZone: timeZone)
            return AttachmentFacts(kind: .image, captureDate: date, captureDateHasZone: zoned, messageDate: messageDate,
                                   width: w, height: h, fileBytes: bytes)
        case .video:
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
            let shown = size.applying(transform)
            let duration = (try? await asset.load(.duration).seconds) ?? 0
            var date: Date?
            var zoned = false
            if let item = try? await asset.load(.creationDate) {
                // QuickTime's com.apple.quicktime.creationdate is an ISO date with a zone.
                if let s = try? await item.load(.stringValue), let d = isoDate(s) { date = d; zoned = true }
                else if let d = try? await item.load(.dateValue) { date = d; zoned = true }
            }
            return AttachmentFacts(kind: .video, captureDate: date, captureDateHasZone: zoned, messageDate: messageDate,
                                   width: Int(abs(shown.width).rounded()), height: Int(abs(shown.height).rounded()),
                                   duration: duration.isFinite ? duration : 0, fileBytes: bytes)
        default:
            return nil
        }
    }

    /// EXIF "yyyy:MM:dd HH:mm:ss" plus optional "+hh:mm". Unzoned dates are read in `timeZone`.
    static func exifDate(_ s: String?, offset: String?, timeZone: TimeZone) -> (Date?, Bool) {
        guard let s, s.count >= 19 else { return (nil, false) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let offset, let tz = zone(offset) {
            f.timeZone = tz
            return (f.date(from: String(s.prefix(19))), true)
        }
        f.timeZone = timeZone
        return (f.date(from: String(s.prefix(19))), false)
    }

    static func zone(_ offset: String) -> TimeZone? {
        let p = offset.split(separator: ":")
        guard p.count == 2, let h = Int(p[0].dropFirst()), let m = Int(p[1]) else { return nil }
        let sign = offset.hasPrefix("-") ? -1 : 1
        return TimeZone(secondsFromGMT: sign * (h * 3600 + m * 60))
    }

    static func isoDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        // QuickTime sometimes writes "+0100" without a colon.
        let g = DateFormatter()
        g.locale = Locale(identifier: "en_US_POSIX")
        g.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return g.date(from: s)
    }
}
