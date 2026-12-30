import Foundation

/// What a plugin prints as JSON. See docs/plugins.md.
struct PluginResponse: Decodable {
    let view: PluginContent?
    let widget: PluginWidget?
    let message: PluginMessage?
    let copy: PluginCopy?
}

struct PluginMessage: Decodable, Equatable {
    enum Style: String, Decodable {
        case success, failure
    }

    let text: String
    let style: Style
}

/// Text for the clipboard, with formatting for apps that support it.
struct PluginCopy: Decodable, Hashable {
    let text: String
    let html: String?
}

enum PluginContent: Decodable {
    case list(PluginList)
    case form(PluginForm)
    case text(PluginText)

    private enum CodingKeys: CodingKey {
        case type
    }

    private enum Kind: String, Decodable {
        case list, form, text
    }

    init(from decoder: Decoder) throws {
        switch try decoder.container(keyedBy: CodingKeys.self).decode(Kind.self, forKey: .type) {
        case .list: self = .list(try PluginList(from: decoder))
        case .form: self = .form(try PluginForm(from: decoder))
        case .text: self = .text(try PluginText(from: decoder))
        }
    }

    /// Seconds until the plugin should run again.
    var refresh: Double? {
        switch self {
        case .list(let list): list.refresh
        case .text(let text): text.refresh
        case .form: nil
        }
    }
}

struct PluginList: Decodable {
    struct Section: Decodable {
        let title: String?
        let items: [Item]
    }

    struct Item: Decodable, Identifiable {
        let id: String
        /// Beside the lines.
        let image: PluginImage?
        let lines: [Line]
        /// Found by these too, besides what the lines show.
        let keywords: [String]?
        /// The first runs with Return, unless another is the default, and the
        /// next with Command-Return.
        let actions: [PluginAction]?
    }

    struct Line: Decodable {
        let left: [Part]?
        let right: [Part]?
    }

    struct Part: Decodable {
        let text: String?
        /// Name of an SF Symbol.
        let icon: String?
        /// Text on a colored background.
        let tag: String?
        let progress: PluginProgress?
        let color: PluginColor?
    }

    let title: String?
    let placeholder: String?
    let emptyText: String?
    let sections: [Section]
    let refresh: Double?
    /// Arguments that make the plugin search for what the user types.
    let search: [String]?
}

struct PluginText: Decodable {
    let title: String?
    let text: String
    let actions: [PluginAction]?
    let refresh: Double?
}

struct PluginForm: Decodable {
    struct Field: Decodable, Identifiable {
        enum Kind: String, Decodable {
            case text, multiline, password, checkbox, choice, note
        }

        let id: String
        let type: Kind
        let title: String?
        let help: String?
        /// Shown while the field is empty.
        let placeholder: String?
        let value: PluginValue?
        let choices: [String]?
        /// Whether something other than the choices may be typed.
        let allowsOther: Bool?
    }

    struct Submit: Decodable {
        let title: String
        let run: [String]
    }

    let title: String?
    let fields: [Field]
    let submit: Submit
}

/// What the user enters in a form.
enum PluginValue: Codable, Hashable {
    case text(String)
    case isOn(Bool)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let isOn = try? container.decode(Bool.self) {
            self = .isOn(isOn)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let text): try container.encode(text)
        case .isOn(let isOn): try container.encode(isOn)
        }
    }
}

enum PluginColor: String, Decodable {
    case primary, secondary, red, orange, yellow, green, blue, purple
}
