import Foundation

/// Where to get a plugin from, as the user typed it.
struct PluginAddress {
    let repository: String
    /// What the plugin's folder will be called.
    let folderName: String

    init(_ text: String) throws {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("~/") || text.hasPrefix("/") {
            text = NSString(string: text).expandingTildeInPath
        } else if text.wholeMatch(of: #/[\w\-]+(\.[\w\-]+)+\/.+/#) != nil {
            text = "https://" + text
        }
        let isSafe = ["https://", "ssh://", "file://", "/"].contains(where: text.hasPrefix)
            || text.wholeMatch(of: #/\w[\w.\-]*@[\w.\-]+:.+/#) != nil
        guard isSafe else {
            // Anyone on the way could replace the code.
            throw PluginError(text.hasPrefix("http://") || text.hasPrefix("git://")
                ? "This address isn’t secure. Use one that starts with https."
                : "This isn’t the address of a Git repository.")
        }
        if text.hasPrefix("https://") {
            // Such as the tab that was open in the browser.
            text = String(text.prefix { $0 != "?" && $0 != "#" })
        }
        while text.hasSuffix("/") { text.removeLast() }
        repository = text

        var name = text.split(whereSeparator: { $0 == "/" || $0 == ":" }).last.map(String.init) ?? ""
        if name.hasSuffix(".git") { name.removeLast(4) }
        // Sift skips hidden folders.
        guard name.wholeMatch(of: #/[A-Za-z0-9_][A-Za-z0-9._\-]*/#) != nil else {
            throw PluginError("This isn’t the address of a Git repository.")
        }
        folderName = name
    }
}
