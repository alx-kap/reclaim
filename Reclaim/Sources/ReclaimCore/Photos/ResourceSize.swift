import Photos

/// Wraps the undocumented PHAssetResource KVC keys in one place so they can be swapped out.
public enum ResourceSize {
    /// Bytes of a resource, from the undocumented "fileSize" key. nil if the key is missing.
    public static func bytes(of resource: PHAssetResource) -> Int64? {
        guard resource.responds(to: NSSelectorFromString("fileSize")) else { return nil }
        if let n = resource.value(forKey: "fileSize") as? NSNumber { return n.int64Value }
        return nil
    }

    /// Whether the resource's file is on this Mac (undocumented; getter is `isLocallyAvailable`,
    /// so KVC key "locallyAvailable" works but `responds(to: "locallyAvailable")` is false).
    public static func isLocal(_ resource: PHAssetResource) -> Bool? {
        guard resource.responds(to: NSSelectorFromString("isLocallyAvailable")) else { return nil }
        return (resource.value(forKey: "locallyAvailable") as? NSNumber)?.boolValue
    }
}
