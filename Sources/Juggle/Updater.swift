import AppKit
import CryptoKit
import JuggleCore
import JuggleText

/// 检查更新。只问 GitHub 最新的版本号，有新版只在设置旁边写一句；下载和换上都等你点了才做。
/// 状态都在主线程上改
final class Updater: ObservableObject {
    enum Problem: Error {
        case offline, unclear, damaged, place, other(String)
        var text: String {
            switch self {
            case .offline: return L("没连上 GitHub，稍后再试")
            case .unclear: return L("GitHub 没有给出最新的版本，稍后再试")
            case .damaged: return L("下载的文件不对，没有更新。可以再试一次")
            case .place: return L("Juggle 放在现在的位置换不了，请手动下载替换")
            case .other(let why): return L("没有成功：{1}", why)
            }
        }
    }
    enum Busy { case checking, installing }

    static let autoKey = "autoUpdateCheck"
    static var isAuto: Bool { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }

    /// 比现在这份新的；没有就是空的
    @Published private(set) var release: Release?
    @Published private(set) var busy: Busy?
    @Published private(set) var problem: Problem?
    /// 问过了，现在这份就是最新的
    @Published private(set) var isLatest = false
    /// 从菜单点的，设置页要滚到这一段
    @Published var show = false

    /// 要换的就是正在运行的这一份
    var app = Bundle.main.bundleURL
    var source = ProcessInfo.processInfo.environment["JUGGLE_UPDATE_URL"].flatMap(URL.init) ?? URL(string: "https://api.github.com/repos/AdolphKevin/juggle/releases/latest")!
    var reopen: (URL) -> Void = Updater.quitAndOpen
    private var askedAt = Date.distantPast
    /// 正在问的这一次，没问到要不要说
    private var quiet = true
    private var timer: Timer?

    /// 直接用 swift run 跑起来的没有版本号，也就不用更新
    var mine: String? { Self.info(app)?["CFBundleShortVersionString"] as? String }

    // MARK: 检查

    /// 打开时问一次，之后每天一次
    func start() {
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.checkIfDue() }
        timer?.tolerance = 300
    }

    func checkIfDue(_ now: Date = Date()) {
        if Self.isAuto, now.timeIntervalSince(askedAt) >= 86400 { check(quietly: true) }
    }

    /// quietly：自己去问的，没连上就不说，过一小时再问
    func check(quietly: Bool = false) {
        if busy == .checking, !quietly { quiet = false; return } // 自己去问的还没回来，你又点了：不再问一遍，但结果要告诉你
        guard busy == nil, let mine else { return }
        busy = .checking
        quiet = quietly
        problem = nil
        Task { @MainActor in
            defer { busy = nil }
            do {
                let (data, answer) = try await Self.net.data(from: source)
                guard Self.isOK(answer), let r = Release(data) else { throw Problem.unclear }
                askedAt = Date()
                release = r.isNewer(than: mine) ? r : nil
                isLatest = release == nil
            } catch {
                if !quiet { problem = error as? Problem ?? .offline }
            }
        }
    }

    private static let net: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        // 不写明的话，系统会带上这台电脑的系统版本和你用的语言
        c.httpAdditionalHeaders = ["User-Agent": "Juggle", "Accept-Language": "en"]
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    private static func isOK(_ r: URLResponse) -> Bool { (r as? HTTPURLResponse).map { $0.statusCode == 200 } ?? true }

    // MARK: 更新

    func install() {
        guard busy == nil, let release else { return }
        busy = .installing
        problem = nil
        let app = app, net = Self.net
        Task { @MainActor in
            do {
                try await Self.replace(app, with: release, net)
                reopen(app)
            } catch {
                problem = error as? Problem ?? (error is URLError ? .offline : .other(error.localizedDescription))
            }
            busy = nil
        }
    }

    /// 核对都过了才动原来那份；换到一半不成，就放回去
    private static func replace(_ app: URL, with r: Release, _ net: URLSession) async throws {
        let fm = FileManager.default
        // 没拖进“应用程序”就打开的，系统会放到一个只读的临时位置去运行
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), fm.isWritableFile(atPath: app.deletingLastPathComponent().path),
              let dir = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw Problem.place }
        defer { try? fm.removeItem(at: dir) }

        let (file, answer) = try await net.download(from: r.zip)
        defer { try? fm.removeItem(at: file) }
        guard isOK(answer) else { throw Problem.offline }
        guard SHA256.hash(data: try Data(contentsOf: file)).map({ String(format: "%02x", $0) }).joined() == r.sha256 else { throw Problem.damaged }
        let out = dir.appendingPathComponent("new"), new = out.appendingPathComponent("Juggle.app"), old = dir.appendingPathComponent("old.app")
        try run("/usr/bin/ditto", "-xk", file.path, out.path)
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", new.path)
        guard let now = info(app), let next = info(new), next["CFBundleIdentifier"] as? String == now["CFBundleIdentifier"] as? String,
              next["CFBundleShortVersionString"] as? String == r.version else { throw Problem.damaged }

        do { try fm.moveItem(at: app, to: old) } catch { throw Problem.place }
        do { try fm.moveItem(at: new, to: app) } catch {
            try fm.moveItem(at: old, to: app)
            throw Problem.place
        }
    }

    private static func run(_ tool: String, _ args: String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Problem.damaged }
    }

    /// 不用 Bundle：它会记住第一次读到的，换了新版也还是旧的
    private static func info(_ app: URL) -> [String: Any]? {
        (try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
    }

    /// 自己没法打开自己：留一个等在外面的，等这边退完再打开。十秒还没退就算了
    private static func quitAndOpen(_ app: URL) {
        let p = Process(), env = ProcessInfo.processInfo.environment
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"i=0; while kill -0 "$0" 2>/dev/null; do i=$((i+1)); [ $i -gt 100 ] && exit; sleep 0.1; done; exec /usr/bin/open "$@""#, "\(getpid())"]
            + ["JUGGLE_HOME", "JUGGLE_UPDATE_URL"].flatMap { k in env[k].map { ["--env", "\(k)=\($0)"] } ?? [] } + [app.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
