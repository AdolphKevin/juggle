import Foundation

/// 保留键的顺序和每个值的原样写法的 JSON。改别人的配置文件时，不能把其余内容重排。
public indirect enum JSON {
    case object([(String, JSON)])
    case array([JSON])
    case raw(String) // 字符串、数字、true/false/null，按原文保存

    public struct ParseError: LocalizedError {
        let offset: Int
        public var errorDescription: String? { "配置文件不是标准 JSON（第 \(offset) 个字符附近），没有改动它。" }
    }

    static func string(_ s: String) -> JSON { .raw(Self.quote(s)) }

    var text: String? {
        guard case .raw(let r) = self, r.hasPrefix("\"") else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(r.utf8), options: .fragmentsAllowed)) as? String
    }

    var items: [JSON] { if case .array(let a) = self { return a } else { return [] } }

    subscript(key: String) -> JSON? {
        get { if case .object(let m) = self { return m.first { $0.0 == key }?.1 } else { return nil } }
        set {
            guard case .object(var m) = self else { return }
            let i = m.firstIndex { $0.0 == key }
            switch (i, newValue) {
            case (let i?, let v?): m[i].1 = v
            case (let i?, nil): m.remove(at: i)
            case (nil, let v?): m.append((key, v))
            case (nil, nil): break
            }
            self = .object(m)
        }
    }

    private static func quote(_ s: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public func pretty(_ indent: String = "") -> String {
        let inner = indent + "  "
        switch self {
        case .raw(let r): return r
        case .array(let a):
            return a.isEmpty ? "[]" : "[\n" + a.map { inner + $0.pretty(inner) }.joined(separator: ",\n") + "\n\(indent)]"
        case .object(let m):
            return m.isEmpty ? "{}" : "{\n" + m.map { "\(inner)\(Self.quote($0.0)): \($0.1.pretty(inner))" }.joined(separator: ",\n") + "\n\(indent)}"
        }
    }

    public init(parsing source: String) throws {
        let b = Array(source.utf8)
        // 先用系统解析器把关，后面只管切分
        guard (try? JSONSerialization.jsonObject(with: Data(b), options: .fragmentsAllowed)) != nil else { throw ParseError(offset: 0) }
        var i = 0
        func skip() { while i < b.count, [0x20, 0x0A, 0x0D, 0x09].contains(b[i]) { i += 1 } }
        func expect(_ c: Character) throws {
            skip()
            guard i < b.count, b[i] == c.asciiValue else { throw ParseError(offset: i) }
            i += 1
        }
        func peek(_ c: Character) -> Bool { skip(); return i < b.count && b[i] == c.asciiValue }
        func stringToken() throws -> String {
            skip()
            let start = i
            try expect("\"")
            while i < b.count, b[i] != 0x22 { i += b[i] == 0x5C ? 2 : 1 }
            guard i < b.count else { throw ParseError(offset: start) }
            i += 1
            return String(decoding: b[start..<i], as: UTF8.self)
        }
        func value() throws -> JSON {
            if peek("{") {
                try expect("{")
                var m: [(String, JSON)] = []
                while !peek("}") {
                    if !m.isEmpty { try expect(",") }
                    let k = try stringToken()
                    try expect(":")
                    m.append((JSON.raw(k).text ?? k, try value()))
                }
                try expect("}")
                return .object(m)
            }
            if peek("[") {
                try expect("[")
                var a: [JSON] = []
                while !peek("]") {
                    if !a.isEmpty { try expect(",") }
                    a.append(try value())
                }
                try expect("]")
                return .array(a)
            }
            if peek("\"") { return .raw(try stringToken()) }
            let start = i
            while i < b.count, !",]} \n\r\t".utf8.contains(b[i]) { i += 1 }
            guard i > start else { throw ParseError(offset: i) }
            return .raw(String(decoding: b[start..<i], as: UTF8.self))
        }
        self = try value()
    }
}
