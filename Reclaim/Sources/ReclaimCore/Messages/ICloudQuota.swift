import Foundation

/// Free iCloud space for the signed-in account, as Apple's own `brctl quota` reports it
/// ("1160571429980 bytes of quota remaining in personal account"). There is no public API for
/// the iCloud quota (ARCHITECTURE.md → iCloud quota). Read-only; nil when the tool fails or
/// iCloud is off, and the app falls back to the figures typed in.
public enum ICloudQuota {
    public static let tool = URL(fileURLWithPath: "/usr/bin/brctl")

    /// Runs `brctl quota` off the caller's actor. Gives up after `timeout` seconds.
    public static func freeBytes(timeout: TimeInterval = 10) async -> Int64? {
        await Task.detached { run(timeout: timeout) }.value
    }

    /// The remaining bytes from `brctl quota` output, or nil if it doesn't say.
    public static func parse(_ output: String) -> Int64? {
        for line in output.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ")
            guard words.count >= 4, words[1] == "bytes", line.contains("quota remaining"),
                  let n = Int64(words[0]), n >= 0 else { continue }
            return n
        }
        return nil
    }

    private static func run(timeout: TimeInterval) -> Int64? {
        guard FileManager.default.isExecutableFile(atPath: tool.path) else { return nil }
        let p = Process()
        p.executableURL = tool
        p.arguments = ["quota"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { p.terminate(); return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        guard p.terminationStatus == 0 else { return nil }
        return parse(String(decoding: data, as: UTF8.self))
    }
}
