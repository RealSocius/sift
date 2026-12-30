import Foundation

/// What went wrong with a plugin, in words for the user.
struct PluginError: LocalizedError {
    let errorDescription: String?

    init(_ description: String) {
        errorDescription = description
    }
}

enum PluginDecoding {
    /// Says where in the JSON the mistake is.
    static func explain(_ error: Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        switch error {
        case .keyNotFound(let key, let context):
            return "“\(key.stringValue)” is missing\(place(context))."
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "Wrong kind of value\(place(context))."
        case .dataCorrupted(let context):
            return context.codingPath.isEmpty ? "This isn’t valid JSON." : "\(context.debugDescription)\(place(context))."
        @unknown default:
            return error.localizedDescription
        }
    }

    private static func place(_ context: DecodingError.Context) -> String {
        guard !context.codingPath.isEmpty else { return "" }
        let path = context.codingPath.map { key in key.intValue.map { "[\($0)]" } ?? ".\(key.stringValue)" }
        return " at " + path.joined().trimmingCharacters(in: ["."])
    }
}
