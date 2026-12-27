import Foundation
import SiftBridge

/// Recognizes files people don't look for by name: hidden ones, app data,
/// installed packages, build output, and apps with their contents (app search
/// covers those). Use one per search: it remembers which folders are projects.
struct ClutterFilter {
    /// The same rules for Sift's own index.
    static func indexRules(home: String) -> IndexRules {
        IndexRules(
            generated: generated.map(String.init),
            generatedInProjects: generatedInProjects.map(String.init),
            projectFiles: projectFiles,
            // Folders that Finder shows as one file.
            packages: [
                "band", "bundle", "docset", "fcpbundle", "framework", "imovielibrary", "key", "kext", "logicx",
                "musiclibrary", "numbers", "pages", "photolibrary", "photoslibrary", "playground", "plugin", "rtfd",
                "scptd", "sparsebundle", "tvlibrary", "xcarchive", "xcframework", "xcodeproj", "xcworkspace",
            ],
            skippedExtensions: ["app"],
            skippedPaths: [home + "/Library", home + "/go/pkg/mod"]
        )
    }

    private static let library = NSHomeDirectory() + "/Library/"
    private static let iCloudDrive = library + "Mobile Documents/"

    /// Never made by hand.
    private static let generated: Set<Substring> = [
        "node_modules", "bower_components", "site-packages", "__pycache__", "DerivedData",
    ]
    /// Ordinary names that mean packages or build output inside a project.
    private static let generatedInProjects: Set<Substring> = [
        "vendor", "build", "target", "dist", "out", "obj", "coverage", "venv", "Pods", "Carthage",
    ]
    /// Files that make the folder holding them a project.
    private static let projectFiles = [
        ".git", "package.json", "composer.json", "Cargo.toml", "go.mod", "Package.swift", "Podfile", "Gemfile",
        "pyproject.toml", "requirements.txt", "setup.py", "pom.xml", "build.gradle", "build.gradle.kts",
        "CMakeLists.txt", "Makefile",
    ]

    private var projects: [Substring: Bool] = [:]

    mutating func isClutter(_ path: String) -> Bool {
        if path.hasPrefix(Self.library), !path.hasPrefix(Self.iCloudDrive) { return true }
        // Compares bytes, because this runs for thousands of paths per search.
        let parts = path.utf8.split(separator: UInt8(ascii: "/"))
        for (index, part) in parts.enumerated() {
            if part.first == UInt8(ascii: ".") || part.suffix(4).elementsEqual(".app".utf8) { return true }
            // Only the folders around the item: a folder named "build" itself
            // can still be found.
            guard index < parts.count - 1 else { break }
            let folder = Substring(part)
            if Self.generated.contains(folder) { return true }
            if Self.generatedInProjects.contains(folder), isProject(path[..<part.startIndex]) { return true }
        }
        return path.contains("/go/pkg/mod/")
    }

    /// `folder` ends in a slash.
    private mutating func isProject(_ folder: Substring) -> Bool {
        if let known = projects[folder] { return known }
        let result = Self.projectFiles.contains { FileManager.default.fileExists(atPath: folder + $0) }
        projects[folder] = result
        return result
    }
}
