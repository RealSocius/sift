import Foundation

/// What a plugin shows above the favorites, before the user types.
struct PluginWidget: Decodable {
    /// Beside the lines. A symbol stands in for one that can't be shown.
    let image: PluginImage?
    let lines: [PluginList.Line]
    /// Those with an icon are buttons too.
    let actions: [PluginAction]?
    /// Seconds until the plugin should run again.
    let refresh: Double?
}

/// How far something is.
struct PluginProgress: Decodable {
    private enum Clock: String, Decodable {
        case running, paused
    }

    private let value: Double
    private let total: Double
    /// Makes both numbers seconds. While it runs, the value grows by itself.
    private let clock: Clock?
    private let readAt = Date.now

    private enum CodingKeys: CodingKey {
        case value, total, clock
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        total = try container.decodeIfPresent(Double.self, forKey: .total) ?? 1
        value = try container.decode(Double.self, forKey: .value)
        clock = try container.decodeIfPresent(Clock.self, forKey: .clock)
        // Also keeps the times short enough to show.
        guard total > 0, total < 1_000_000 else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "“total” must be more than 0 and less than a million"
            ))
        }
    }

    var isRunning: Bool { clock == .running }

    /// Between 0 and 1.
    func fraction(at date: Date) -> Double {
        current(at: date) / total
    }

    /// Such as "1:23 / 3:45". Nil if the numbers aren't seconds.
    func times(at date: Date) -> String? {
        clock == nil ? nil : "\(Self.format(current(at: date))) / \(Self.format(total))"
    }

    private func current(at date: Date) -> Double {
        let passed = isRunning ? max(date.timeIntervalSince(readAt), 0) : 0
        return min(max(value + passed, 0), total)
    }

    private static func format(_ seconds: Double) -> String {
        let duration = Duration.seconds(Int(seconds))
        return duration.formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}
