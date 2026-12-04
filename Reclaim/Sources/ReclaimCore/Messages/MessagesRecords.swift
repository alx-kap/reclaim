import Foundation

/// One attachment row from chat.db, with its size measured on disk when the file is here.
public struct AttachmentRecord: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable, CaseIterable {
        case image, video, audio, sticker, linkPreview, other

        public var displayName: String {
            switch self {
            case .image: "Photos"
            case .video: "Videos"
            case .audio: "Audio"
            case .sticker: "Stickers"
            case .linkPreview: "Link previews"
            case .other: "Files and other"
            }
        }
    }

    public var rowID: Int64
    public var guid: String
    /// chat.ROWID; nil when the attachment isn't reachable from any chat (~1% of rows).
    public var chatRowID: Int64?
    /// Sender handle (phone/email) for received attachments; nil when sent by the user.
    public var senderHandle: String?
    public var isFromMe: Bool
    public var date: Date?
    public var mimeType: String?
    public var uti: String?
    public var transferName: String?
    public var kind: Kind
    /// Absolute path (tilde expanded), or nil if Messages never downloaded the file.
    public var path: String?
    public var isOnDisk: Bool
    /// `attachment.total_bytes` as stored.
    public var reportedBytes: Int64
    /// Size of the file on disk, nil when not on this Mac.
    public var fileBytes: Int64?
    /// Live Photo video stored next to an image attachment (no row of its own). 0 for non-images.
    public var livePhotoVideoBytes: Int64
    /// Other unreferenced files in the attachment's folder (mostly same-size copies next to
    /// videos). They use local disk; we don't count them toward iCloud.
    public var extraLocalBytes: Int64

    /// What this attachment costs in iCloud. `total_bytes` already includes a Live Photo's
    /// video (verified: file + video ≈ total_bytes, ARCHITECTURE.md → MessagesScanner), so we
    /// trust it and only fall back to the measured size when it is 0.
    public var bytes: Int64 { reportedBytes > 0 ? reportedBytes : (fileBytes ?? 0) + livePhotoVideoBytes }

    public init(rowID: Int64, guid: String, chatRowID: Int64?, senderHandle: String?, isFromMe: Bool,
                date: Date?, mimeType: String?, uti: String?, transferName: String?, kind: Kind,
                path: String?, isOnDisk: Bool, reportedBytes: Int64, fileBytes: Int64?,
                livePhotoVideoBytes: Int64 = 0, extraLocalBytes: Int64 = 0) {
        self.rowID = rowID
        self.guid = guid
        self.chatRowID = chatRowID
        self.senderHandle = senderHandle
        self.isFromMe = isFromMe
        self.date = date
        self.mimeType = mimeType
        self.uti = uti
        self.transferName = transferName
        self.kind = kind
        self.path = path
        self.isOnDisk = isOnDisk
        self.reportedBytes = reportedBytes
        self.fileBytes = fileBytes
        self.livePhotoVideoBytes = livePhotoVideoBytes
        self.extraLocalBytes = extraLocalBytes
    }

    /// Classifies an attachment row. Link previews have no MIME type and a `dyn.` UTI or
    /// `hide_attachment = 1` (ARCHITECTURE.md → S2).
    public static func kind(mimeType: String?, uti: String?, isSticker: Bool, isHidden: Bool) -> Kind {
        if isSticker { return .sticker }
        if let mime = mimeType?.lowercased() {
            if mime.hasPrefix("image/") { return .image }
            if mime.hasPrefix("video/") { return .video }
            if mime.hasPrefix("audio/") { return .audio }
            return .other
        }
        if isHidden || (uti?.hasPrefix("dyn.") ?? false) { return .linkPreview }
        if uti == "com.apple.private.live-photo-bundle" { return .image }
        return .other
    }
}

/// One Messages conversation with attachment totals.
public struct ConversationRecord: Sendable, Hashable, Codable, Identifiable {
    public var rowID: Int64
    public var guid: String
    public var identifier: String
    public var displayName: String?
    public var isGroup: Bool
    /// Handles (phone/email) of the other participants.
    public var participants: [String]
    public var totals: Totals

    public var id: Int64 { rowID }

    public struct Totals: Sendable, Hashable, Codable {
        public var count = 0
        public var bytes: Int64 = 0
        public var bytesOnDisk: Int64 = 0
        public var livePhotoVideoBytes: Int64 = 0
        public var extraLocalBytes: Int64 = 0
        public var bytesByKind: [AttachmentRecord.Kind: Int64] = [:]
        public var countByKind: [AttachmentRecord.Kind: Int] = [:]
        public var bytesFromMe: Int64 = 0
        public var firstDate: Date?
        public var lastDate: Date?

        public init() {}

        public mutating func add(_ a: AttachmentRecord) {
            count += 1
            bytes += a.bytes
            if a.isOnDisk { bytesOnDisk += a.bytes }
            livePhotoVideoBytes += a.livePhotoVideoBytes
            extraLocalBytes += a.extraLocalBytes
            bytesByKind[a.kind, default: 0] += a.bytes
            countByKind[a.kind, default: 0] += 1
            if a.isFromMe { bytesFromMe += a.bytes }
            if let d = a.date {
                firstDate = min(firstDate ?? d, d)
                lastDate = max(lastDate ?? d, d)
            }
        }
    }

    public init(rowID: Int64, guid: String, identifier: String, displayName: String?, isGroup: Bool,
                participants: [String], totals: Totals = Totals()) {
        self.rowID = rowID
        self.guid = guid
        self.identifier = identifier
        self.displayName = displayName
        self.isGroup = isGroup
        self.participants = participants
        self.totals = totals
    }

    /// chat.style: 43 = group, 45 = one-to-one.
    public static func isGroup(style: Int64) -> Bool { style == 43 }
}
