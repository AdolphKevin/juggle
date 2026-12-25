import Foundation

/// 把随应用带来的命令放到固定位置，应用挪了地方 hook 也不会断
public enum Tool {
    public static func place(from source: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return }
        defer { try? placeOpener() }
        guard !fm.contentsEqual(atPath: source.path, andPath: Home.tool.path) else { return }
        try fm.createDirectory(at: Home.tool.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = Home.tool.appendingPathExtension("new")
        try? fm.removeItem(at: tmp)
        try fm.copyItem(at: source, to: tmp)
        guard rename(tmp.path, Home.tool.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    static func placeOpener() throws {
        guard (try? String(contentsOf: Launch.opener, encoding: .utf8)) != Launch.openerText else { return }
        try Launch.openerText.write(to: Launch.opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Launch.opener.path)
    }
}
