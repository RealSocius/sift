import AppKit
import SiftBridge

/// Everything the panel shows about the selected entry.
struct ClipboardPreview {
    enum Content {
        case text(String)
        case image(NSImage)
    }

    struct Fact: Identifiable {
        let title: String
        let value: String

        var id: String { title }
    }

    /// Laying out more text than this takes noticeably long.
    private static let maxCharacters = 10_000

    let id: Int64
    let content: Content
    let facts: [Fact]

    /// Nil if the entry is gone.
    init?(entry: ClipboardEntry, history: ClipboardHistory) throws {
        let contentFacts: [Fact]
        switch entry.summary {
        case .text:
            guard case .text(let text) = try history.content(id: entry.id) else { return nil }
            content = .text(String(text.prefix(Self.maxCharacters)))
            contentFacts = [
                Fact(title: "Type", value: "Text"),
                Fact(title: "Characters", value: text.count.formatted()),
                Fact(title: "Words", value: text.split(whereSeparator: \.isWhitespace).count.formatted()),
            ]
        case .image(let width, let height):
            guard let data = try history.thumbnail(id: entry.id), let image = NSImage(data: data) else { return nil }
            content = .image(image)
            contentFacts = [
                Fact(title: "Type", value: "Image"),
                Fact(title: "Dimensions", value: "\(width) × \(height)"),
            ]
        }
        id = entry.id
        facts = [entry.source.map { Fact(title: "Source", value: $0) }].compactMap(\.self)
            + contentFacts
            + [Fact(title: "Copied", value: entry.copiedDate.formattedDayAndTime)]
    }
}

extension ClipboardEntry {
    var copiedDate: Date {
        Date(timeIntervalSince1970: TimeInterval(copiedAt))
    }
}

extension Date {
    private static let dayFormatter = makeFormatter(timeStyle: .none)
    private static let dayAndTimeFormatter = makeFormatter(timeStyle: .short)

    /// Such as "Today" or "Dec 20, 2026".
    var formattedDay: String {
        Self.dayFormatter.string(from: self)
    }

    /// Such as "Today at 11:01".
    var formattedDayAndTime: String {
        Self.dayAndTimeFormatter.string(from: self)
    }

    private static func makeFormatter(timeStyle: DateFormatter.Style) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = timeStyle
        formatter.doesRelativeDateFormatting = true
        return formatter
    }
}
