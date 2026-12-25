import AppKit
import JuggleHooks
import JuggleSound
import JuggleText

/// 到点和休息结束时响什么。每个时刻各选各的，可以是内置音色，也可以是自己的音频。
enum Chime {
    static let volumeKey = "chimeVolume"
    static let defaultVolume = 0.65
    static var volume: Double { UserDefaults.standard.object(forKey: volumeKey) as? Double ?? defaultVolume }

    /// 播放时要一直留着，放掉就断了
    private(set) static var playing: NSSound?
    /// 自己的音频可能是整首歌，响这么久就够了
    private static let limit: TimeInterval = 15
    private static var stopTimer: Timer?

    static func play(_ moment: Tone.Moment, preview: Bool = false) {
        let sound = choice(moment) == fileChoice
            ? file(moment).flatMap { NSSound(contentsOf: $0, byReference: true) } : nil
        // 自己的音频丢了或读不了，就退回内置的，不能到点没声音
        let tone = Tone(rawValue: choice(moment)) ?? standard(moment)
        // 真到点时开头留半秒，等蓝牙耳机醒过来；试听就马上响
        start(sound ?? NSSound(data: tone.wav(moment, lead: preview ? 0.05 : 0.5)))
    }

    private static func start(_ sound: NSSound?) {
        #if SELFTEST
        sound?.volume = 0 // 自检时不出声
        #else
        sound?.volume = Float(volume)
        #endif
        playing?.stop()
        playing = sound
        sound?.play()
        stopTimer?.invalidate()
        stopTimer = Timer.scheduledTimer(withTimeInterval: limit, repeats: false) { _ in if playing === sound { sound?.stop() } }
    }

    // MARK: 选了哪个

    static let fileChoice = "file"
    static func key(_ m: Tone.Moment) -> String { m == .focusEnd ? "toneFocusEnd" : "toneRestEnd" }
    static func standard(_ m: Tone.Moment) -> Tone { m == .focusEnd ? .bowl : .marimba }
    static func choice(_ m: Tone.Moment) -> String { UserDefaults.standard.string(forKey: key(m)) ?? standard(m).rawValue }
    static func choose(_ id: String, _ m: Tone.Moment) { UserDefaults.standard.set(id, forKey: key(m)) }

    // MARK: 自己的音频

    static func fileName(_ m: Tone.Moment) -> String? { UserDefaults.standard.string(forKey: key(m) + "File") }

    private static func file(_ m: Tone.Moment) -> URL? {
        fileName(m).map { folder(m).appendingPathComponent($0) }
    }
    private static func folder(_ m: Tone.Moment) -> URL { Home.dir.appendingPathComponent("sounds/" + key(m)) }

    /// 复制一份存起来，原文件挪走、删掉也不影响
    static func use(_ url: URL, _ m: Tone.Moment) throws {
        guard NSSound(contentsOf: url, byReference: true) != nil else { throw Unplayable() }
        let fm = FileManager.default, dir = folder(m), part = dir.appendingPathExtension("new")
        try? fm.removeItem(at: part)
        try fm.createDirectory(at: part, withIntermediateDirectories: true)
        try fm.copyItem(at: url, to: part.appendingPathComponent(url.lastPathComponent))
        try? fm.removeItem(at: dir)
        try fm.moveItem(at: part, to: dir)
        UserDefaults.standard.set(url.lastPathComponent, forKey: key(m) + "File")
        choose(fileChoice, m)
    }

    struct Unplayable: LocalizedError { var errorDescription: String? { L("这个文件播放不了，换一个试试") } }
}
