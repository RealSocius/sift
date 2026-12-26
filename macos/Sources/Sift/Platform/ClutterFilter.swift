import Foundation

/// Recognizes files people don't look for by name: hidden ones, app data,
/// installed packages, build output, and apps with their contents (app search
/// covers those). Use one per search: it remembers which folders are projects.
struct ClutterFilter {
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
        if path.contains("/.") || path.contains("/go/pkg/mod/")
            || path.hasSuffix(".app") || path.contains(".app/")
            || (path.hasPrefix(Self.library) && !path.hasPrefix(Self.iCloudDrive)) {
            return true
        }
        // Only the folders around the item: a folder named "build" itself can
        // still be found.
        for folder in path.split(separator: "/").dropLast() {
            if Self.generated.contains(folder) { return true }
            if Self.generatedInProjects.contains(folder), isProject(path[..<folder.startIndex]) { return true }
        }
        return false
    }

    /// `folder` ends in a slash.
    private mutating func isProject(_ folder: Substring) -> Bool {
        if let known = projects[folder] { return known }
        let result = Self.projectFiles.contains { FileManager.default.fileExists(atPath: folder + $0) }
        projects[folder] = result
        return result
    }
}
