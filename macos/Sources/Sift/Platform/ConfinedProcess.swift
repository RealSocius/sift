import Foundation
import os

/// Runs a program that doesn't inherit what macOS lets Sift do.
///
/// Programs normally share the permissions of the app that starts them, such
/// as Full Disk Access. Foundation's Process can't prevent that.
final class ConfinedProcess {
    private struct State {
        /// Nil before it starts and after it ends.
        var id: pid_t?
        var isCancelled = false
    }

    private typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32

    /// Undocumented, but also used by browsers and debuggers.
    private static let disclaim: Disclaim? = {
        // -2 is RTLD_DEFAULT, which Swift can't import.
        let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim")
        return symbol.map { unsafeBitCast($0, to: Disclaim.self) }
    }()

    /// Seconds a program has to end by itself when asked to.
    private static let grace: Double = 2

    private let state = OSAllocatedUnfairLock(initialState: State())

    var isCancelled: Bool {
        state.withLock { $0.isCancelled }
    }

    /// Waits until the program ends and returns what it printed. Throws if it
    /// fails or takes longer than `timeout` seconds.
    func run(
        _ arguments: [String], in folder: URL, environment: [String: String], input: Data = Data(), timeout: Double
    ) throws -> Data {
        let standardInput = Pipe(), standardOutput = Pipe(), standardError = Pipe()
        let id = try start(
            arguments, in: folder, environment: environment,
            streams: [standardInput.fileHandleForReading, standardOutput.fileHandleForWriting, standardError.fileHandleForWriting]
        )
        // Only the program may hold these ends, or reading would never finish.
        try standardInput.fileHandleForReading.close()
        try standardOutput.fileHandleForWriting.close()
        try standardError.fileHandleForWriting.close()

        let hasTimedOut = OSAllocatedUnfairLock(initialState: false)
        let timer = DispatchWorkItem { [weak self] in
            hasTimedOut.withLock { $0 = true }
            self?.terminate()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        defer { timer.cancel() }

        // At the same time, because a full pipe makes the program wait.
        var output = Data(), errors = Data()
        let streams = DispatchGroup()
        DispatchQueue.global().async(group: streams) { Self.write(input, to: standardInput.fileHandleForWriting) }
        DispatchQueue.global().async(group: streams) { output = standardOutput.fileHandleForReading.readDataToEndOfFile() }
        DispatchQueue.global().async(group: streams) { errors = standardError.fileHandleForReading.readDataToEndOfFile() }
        // A program that left its group can't be ended, but may hold the pipes.
        guard streams.wait(timeout: .now() + timeout + Self.grace + 1) == .success else {
            _ = waitForExit(of: id)
            throw PluginError(Self.explain(timeout: timeout))
        }

        let status = waitForExit(of: id)
        if hasTimedOut.withLock({ $0 }) { throw PluginError(Self.explain(timeout: timeout)) }
        guard status == 0 else { throw PluginError(Self.explain(errors, status: status)) }
        return output
    }

    /// Starts a program that keeps running, and returns what to write to and to
    /// read from. It ends when `cancel` is called or its input closes.
    func open(
        _ arguments: [String], in folder: URL, environment: [String: String]
    ) throws -> (input: FileHandle, output: FileHandle) {
        let standardInput = Pipe(), standardOutput = Pipe()
        let id = try start(
            arguments, in: folder, environment: environment,
            streams: [standardInput.fileHandleForReading, standardOutput.fileHandleForWriting, .nullDevice]
        )
        // Collects it once it has ended.
        DispatchQueue.global(qos: .utility).async { _ = self.waitForExit(of: id) }
        try standardInput.fileHandleForReading.close()
        try standardOutput.fileHandleForWriting.close()
        Self.ignoreClosedPipe(standardInput.fileHandleForWriting)
        return (standardInput.fileHandleForWriting, standardOutput.fileHandleForReading)
    }

    /// Ends the program and everything it started.
    func cancel() {
        state.withLock { $0.isCancelled = true }
        terminate()
    }

    private func terminate() {
        send(SIGTERM)
        // Some programs ignore that, such as interactive shells.
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.grace) { self.send(SIGKILL) }
    }

    private func send(_ signal: Int32) {
        // Inside the lock, so the id can't belong to another program by now.
        state.withLock { state in
            if let id = state.id { kill(-id, signal) }
        }
    }

    private func start(
        _ arguments: [String], in folder: URL, environment: [String: String], streams: [FileHandle]
    ) throws -> pid_t {
        guard let disclaim = Self.disclaim else {
            throw PluginError("This version of macOS doesn’t let Sift run other programs safely.")
        }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Its own session, so that ending it also ends what it started.
        posix_spawnattr_setflags(
            &attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK)
        )
        // Background threads block signals, and the program would inherit that.
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)
        guard disclaim(&attributes, 1) == 0 else { throw PluginError("Sift couldn’t limit what the program may do.") }

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        for (target, stream) in streams.enumerated() {
            posix_spawn_file_actions_adddup2(&fileActions, stream.fileDescriptor, Int32(target))
        }
        posix_spawn_file_actions_addchdir_np(&fileActions, folder.path)

        // env looks the program up in its own search path.
        let command = (["/usr/bin/env"] + arguments).map { strdup($0) } + [nil]
        let variables = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (command + variables).forEach { free($0) } }

        return try state.withLockUnchecked { state in
            guard !state.isCancelled else { throw CancellationError() }
            var id: pid_t = 0
            let error = posix_spawn(&id, "/usr/bin/env", &fileActions, &attributes, command, variables)
            guard error == 0 else { throw PluginError(String(cString: strerror(error))) }
            state.id = id
            return id
        }
    }

    private func waitForExit(of id: pid_t) -> Int32 {
        // Waits without collecting it, so the id stays reserved until it is cleared.
        var information = siginfo_t()
        while waitid(P_PID, id_t(id), &information, WEXITED | WNOWAIT) == -1, errno == EINTR {}
        state.withLock { $0.id = nil }
        var status: Int32 = 0
        while waitpid(id, &status, 0) == -1, errno == EINTR {}
        return status
    }

    /// A program may end without reading, which must not end Sift too.
    private static func ignoreClosedPipe(_ pipe: FileHandle) {
        _ = fcntl(pipe.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    private static func write(_ input: Data, to pipe: FileHandle) {
        ignoreClosedPipe(pipe)
        try? pipe.write(contentsOf: input)
        try? pipe.close()
    }

    private static func explain(timeout: Double) -> String {
        "The plugin took longer than \(Int(timeout)) seconds."
    }

    private static func explain(_ errors: Data, status: Int32) -> String {
        let lastLine = String(decoding: errors, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .last { !$0.allSatisfy(\.isWhitespace) }
        return lastLine.map(String.init) ?? "The plugin ended with status \(status)."
    }
}
