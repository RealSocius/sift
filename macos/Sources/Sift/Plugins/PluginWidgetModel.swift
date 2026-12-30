import Foundation
import Observation

/// One widget, which runs its plugin only while the user can see it.
@Observable
final class PluginWidgetModel: Identifiable {
    enum Content {
        case card(PluginWidget)
        case problem(String)
    }

    /// Seconds. Shorter than for pages, because nobody waits for a widget.
    private static let timeout: Double = 10

    let command: PluginCommand
    /// Nil until the plugin answers, and while it has nothing to show. Stays
    /// when the search closes, so that the next one starts with it.
    private(set) var content: Content?

    /// Called when `content` changes.
    @ObservationIgnored var onChanged: () -> Void = {}
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isRunningAction = false
    @ObservationIgnored private var process: ConfinedProcess?
    @ObservationIgnored private var nextLoad: DispatchWorkItem?
    /// Seconds between loads, as the plugin last asked for.
    @ObservationIgnored private var refresh: Double?

    init(command: PluginCommand) {
        self.command = command
    }

    var id: String { command.id }

    /// The one for Return first, then as the plugin ordered them.
    var actions: [PluginAction] {
        let actions = orderedActions
        guard let index = actions.firstIndex(where: \.isDefault) else { return actions }
        return [actions[index]] + actions[..<index] + actions[(index + 1)...]
    }

    /// In the plugin's order. If there are too many, the one for Return stays.
    func buttons(atMost limit: Int) -> [PluginAction] {
        let buttons = orderedActions.filter { $0.icon != nil }
        guard let index = buttons.firstIndex(where: \.isDefault), index >= limit else { return Array(buttons.prefix(limit)) }
        return buttons.prefix(limit - 1) + [buttons[index]]
    }

    private var orderedActions: [PluginAction] {
        if case .card(let card) = content { card.actions ?? [] } else { [] }
    }

    func start() {
        isVisible = true
        load()
    }

    /// Lets a running action finish, because it may be halfway through.
    func stop() {
        isVisible = false
        cancelLoad()
    }

    func load() {
        // The action loads again when it is done.
        guard isVisible, !isRunningAction else { return }
        cancelLoad()
        process = PluginCall(command: command).start(timeout: Self.timeout) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let response): show(response.widget)
            case .failure(let error): show(.problem(error.localizedDescription))
            }
            // After a failure too, which may only be a lost connection.
            scheduleLoad()
        }
    }

    /// Returns false if another action is still running.
    func run(_ arguments: [String], onFinish: @escaping (Result<PluginResponse, Error>) -> Void) -> Bool {
        guard !isRunningAction else { return false }
        isRunningAction = true
        // Would show how things were before the action.
        cancelLoad()
        _ = PluginCall(command: command, arguments: arguments).start { [weak self] result in
            guard let self else { return }
            isRunningAction = false
            if case .success(let response) = result, let widget = response.widget {
                show(widget)
                scheduleLoad()
            } else {
                load()
            }
            onFinish(result)
        }
        return true
    }

    private func show(_ widget: PluginWidget?) {
        refresh = widget?.refresh ?? refresh
        show(widget.map(Content.card))
    }

    private func show(_ newContent: Content?) {
        content = newContent
        onChanged()
    }

    private func cancelLoad() {
        nextLoad?.cancel()
        process?.cancel()
    }

    private func scheduleLoad() {
        nextLoad?.cancel()
        guard isVisible, let refresh else { return }
        let next = DispatchWorkItem { [weak self] in self?.load() }
        nextLoad = next
        // A plugin that asks for less would run all the time.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(refresh, 1), execute: next)
    }
}
