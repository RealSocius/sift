import Foundation
import Observation

/// Updates Sift through the bundled scripts/install.sh. This is the only part
/// of Sift that uses the network, and it runs only when the user asks.
@Observable
final class Updater {
    enum State: Equatable {
        case idle, checking, upToDate, installing
        case available(String)
        case failed(String)
    }

    private(set) var state = State.idle

    func check() {
        state = .checking
        run(["--check"]) { [weak self] output in
            self?.state = output.isEmpty ? .upToDate : .available(output)
        }
    }

    /// If this works, the script quits Sift and opens the new version.
    func install() {
        state = .installing
        run([]) { [weak self] _ in self?.state = .upToDate }
    }

    private func run(_ arguments: [String], onSuccess: @escaping (String) -> Void) {
        guard let script = Bundle.main.path(forResource: "install", ofType: "sh") else {
            state = .failed("This copy of Sift can’t update itself.")
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script] + arguments
        // Not Sift's own environment: whoever started Sift could use that to
        // make the script run other code or download from elsewhere.
        process.environment = [
            "HOME": NSHomeDirectory(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "SIFT_APP": Bundle.main.bundlePath,
            "TMPDIR": NSTemporaryDirectory(),
        ]
        let output = Pipe()
        let errors = Pipe()
        // While installing Sift quits first, and the script must not fail
        // because nobody reads its output.
        process.standardOutput = arguments.isEmpty ? FileHandle.nullDevice : output
        process.standardError = errors
        process.terminationHandler = { [weak self] process in
            // Both are far smaller than a pipe's buffer.
            let text = arguments.isEmpty ? "" : Self.read(output)
            let error = Self.read(errors)
            DispatchQueue.main.async {
                if process.terminationStatus == 0 {
                    onSuccess(text)
                } else {
                    logger.error("Update failed: \(error, privacy: .public)")
                    self?.state = .failed(error.components(separatedBy: "\n").last ?? "")
                }
            }
        }
        do {
            try process.run()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private static func read(_ pipe: Pipe) -> String {
        String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
