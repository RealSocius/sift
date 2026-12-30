import AppKit

/// Looks for something on the web, in the browser. Sift itself sends nothing.
enum WebSearch {
    static let key = "webSearch"
    static let engineKey = "webSearchEngine"
    static let customAddressKey = "webSearchAddress"
    /// Stands for the search text in an address, as in most browsers.
    static let placeholder = "%s"

    /// False also if the user's own address doesn't work.
    static var isAvailable: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true && url(for: "test") != nil
    }

    static var engineName: String {
        let engine = SearchEngine.saved
        return engine == .custom ? url(for: "test")?.host() ?? engine.name : engine.name
    }

    /// Returns false if there is no address to open.
    static func open(_ text: String) -> Bool {
        guard let url = url(for: text) else { return false }
        return NSWorkspace.shared.open(url)
    }

    static func url(for text: String) -> URL? {
        let address = SearchEngine.saved.address ?? UserDefaults.standard.string(forKey: customAddressKey) ?? ""
        return url(for: text, address: address)
    }

    /// Nil unless `address` is a web address with a place for the text.
    static func url(for text: String, address: String) -> URL? {
        // Leaves nothing that has a meaning in an address, such as & and +.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains(placeholder), let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: address.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: placeholder, with: encoded)),
              ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false else { return nil }
        return url
    }
}

enum SearchEngine: String, CaseIterable {
    case google, duckDuckGo, bing, ecosia, startpage, kagi, custom

    static let standard = SearchEngine.google

    static var saved: SearchEngine {
        UserDefaults.standard.string(forKey: WebSearch.engineKey).flatMap(Self.init) ?? standard
    }

    var name: String {
        switch self {
        case .google: "Google"
        case .duckDuckGo: "DuckDuckGo"
        case .bing: "Bing"
        case .ecosia: "Ecosia"
        case .startpage: "Startpage"
        case .kagi: "Kagi"
        case .custom: "Other"
        }
    }

    /// Nil for the one the user enters.
    var address: String? {
        switch self {
        case .google: "https://www.google.com/search?q=%s"
        case .duckDuckGo: "https://duckduckgo.com/?q=%s"
        case .bing: "https://www.bing.com/search?q=%s"
        case .ecosia: "https://www.ecosia.org/search?q=%s"
        case .startpage: "https://www.startpage.com/do/search?query=%s"
        case .kagi: "https://kagi.com/search?q=%s"
        case .custom: nil
        }
    }
}
