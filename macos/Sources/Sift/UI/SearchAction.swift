/// Something the user can do with a search result.
enum SearchAction {
    case open, showInFinder, copyPath, addFavorite, removeFavorite

    var title: String {
        switch self {
        case .open: "Open"
        case .showInFinder: "Show in Finder"
        case .copyPath: "Copy Path"
        case .addFavorite: "Add to Favorites"
        case .removeFavorite: "Remove from Favorites"
        }
    }

    /// As menus show them. `SearchPanel` handles them.
    var keys: String {
        switch self {
        case .open: "↩"
        case .showInFinder: "⌘↩"
        case .copyPath: "⌥⌘C"
        case .addFavorite, .removeFavorite: "⇧⌘F"
        }
    }
}
