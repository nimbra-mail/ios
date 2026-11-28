import Foundation
import NimbraCore

/// An SRV record's data (RFC 2782): a 16-bit priority, weight and port, then the target as
/// length-prefixed labels, never compressed. A target of the root alone is `.`: the domain
/// says it has no such service. Nil when the data is cut short or the target cannot be read.
nonisolated enum SRVRecordData {
    static func parse(_ bytes: [UInt8]) -> SrvRecord? {
        guard bytes.count >= 7 else { return nil }
        func number(at index: Int) -> UInt16 { UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1]) }
        var labels: [String] = []
        var index = 6
        while index < bytes.count {
            let length = Int(bytes[index])
            index += 1
            if length == 0 {
                let target = labels.isEmpty ? "." : labels.joined(separator: ".")
                return SrvRecord(priority: number(at: 0), weight: number(at: 2), port: number(at: 4), target: target)
            }
            guard length < 64, index + length <= bytes.count,
                  let label = String(bytes: bytes[index ..< index + length], encoding: .utf8) else { return nil }
            labels.append(label)
            index += length
        }
        return nil
    }
}
