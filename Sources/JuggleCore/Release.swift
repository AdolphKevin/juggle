import Foundation

/// 发布出来的一版，从 GitHub 的回答里读
public struct Release: Equatable {
    /// 0.1.2，不带前面的 v
    public let version: String
    /// 写着改了什么的那一页
    public let page: URL
    public let zip: URL
    public let sha256: String

    /// 缺了哪样都不算：没有校验值就没法知道下载的对不对
    public init?(_ data: Data) {
        struct Answer: Decodable {
            struct File: Decodable { let name: String; let browser_download_url: URL; let digest: String? }
            let tag_name: String
            let html_url: URL
            let assets: [File]
        }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), let f = a.assets.first(where: { $0.name == "Juggle.zip" }),
              let sum = f.digest, sum.hasPrefix("sha256:"), Self.numbers(a.tag_name) != nil else { return nil }
        version = a.tag_name.hasPrefix("v") ? String(a.tag_name.dropFirst()) : a.tag_name
        page = a.html_url
        zip = f.browser_download_url
        sha256 = String(sum.dropFirst(7)).lowercased()
    }

    public func isNewer(than mine: String) -> Bool {
        guard var a = Self.numbers(version), var b = Self.numbers(mine) else { return false }
        while a.count < b.count { a.append(0) }
        while b.count < a.count { b.append(0) }
        return b.lexicographicallyPrecedes(a)
    }

    /// 0.1.10 比 0.1.9 新，所以按数字比，不按字比
    private static func numbers(_ v: String) -> [Int]? {
        let p = (v.hasPrefix("v") ? v.dropFirst() : v[...]).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return p.isEmpty || p.contains(where: { $0 == nil || $0! < 0 }) ? nil : p.compactMap { $0 }
    }
}
