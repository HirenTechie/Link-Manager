import Foundation

/// Checks on links added to a shared folder, where the person adding them may not be trusted.
nonisolated enum URLSafety {
    enum Reason: Sendable { case notAWebLink, tooLong }
    enum Check: Equatable, Sendable { case allowed, rejected(Reason) }

    static let maxLength = 2048

    static func check(_ string: String) -> Check {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty else {
            return .rejected(.notAWebLink)
        }
        return trimmed.count > maxLength ? .rejected(.tooLong) : .allowed
    }

    /// The host as it should be shown: lowercased, with any non-ASCII label in punycode
    /// ("xn--…"), so letters that only look like "o" can't pass as the real site.
    static func displayHost(for string: String) -> String {
        guard let host = host(of: string) else { return "" }
        return host.split(separator: ".", omittingEmptySubsequences: false).map { label in
            label.allSatisfy(\.isASCII) ? String(label) : "xn--" + Punycode.encode(String(label))
        }.joined(separator: ".")
    }

    /// True when nobody in the folder has added a link from this site before.
    static func isNewSite(_ host: String, knownHosts: Set<String>) -> Bool {
        !knownHosts.map(bare).contains(bare(host))
    }

    private static func host(of string: String) -> String? {
        // URLComponents rejects non-ASCII hosts, so pull the host out by hand.
        guard let schemeEnd = string.range(of: "://") else { return nil }
        let rest = string[schemeEnd.upperBound...]
        let authority = rest.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        let hostAndPort = authority.split(separator: "@").last ?? authority[...]
        let host = hostAndPort.split(separator: ":").first.map(String.init) ?? ""
        return host.isEmpty ? nil : host.lowercased()
    }

    private static func bare(_ host: String) -> String {
        let lower = host.lowercased()
        return lower.hasPrefix("www.") ? String(lower.dropFirst(4)) : lower
    }
}

/// RFC 3492 encoder for one domain label (without the "xn--" prefix).
nonisolated enum Punycode {
    static func encode(_ input: String) -> String {
        let base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700
        let scalars = input.unicodeScalars.map { Int($0.value) }
        var output = String(String.UnicodeScalarView(input.unicodeScalars.filter(\.isASCII)))
        let basicCount = output.unicodeScalars.count
        var handled = basicCount
        if basicCount > 0 { output.append("-") }

        func digit(_ d: Int) -> Character {
            Character(UnicodeScalar(UInt8(d < 26 ? d + 97 : d + 22)))
        }
        func adapt(_ delta: Int, _ count: Int, _ first: Bool) -> Int {
            var delta = first ? delta / damp : delta / 2
            delta += delta / count
            var k = 0
            while delta > ((base - tMin) * tMax) / 2 {
                delta /= base - tMin
                k += base
            }
            return k + (base - tMin + 1) * delta / (delta + skew)
        }

        var n = 128, delta = 0, bias = 72
        while handled < scalars.count {
            let m = scalars.filter { $0 >= n }.min()!
            delta += (m - n) * (handled + 1)
            n = m
            for c in scalars {
                if c < n { delta += 1 }
                if c == n {
                    var q = delta, k = base
                    while true {
                        let t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                        if q < t { break }
                        output.append(digit(t + (q - t) % (base - t)))
                        q = (q - t) / (base - t)
                        k += base
                    }
                    output.append(digit(q))
                    bias = adapt(delta, handled + 1, handled == basicCount)
                    delta = 0
                    handled += 1
                }
            }
            delta += 1
            n += 1
        }
        return output
    }
}
