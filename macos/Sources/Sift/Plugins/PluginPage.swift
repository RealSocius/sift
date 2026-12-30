import Foundation
import Observation

/// One step into a plugin: what a run of it shows.
@Observable
final class PluginPage: Identifiable {
    enum Content {
        case list(PluginListModel)
        case form(PluginFormModel)
        case text(PluginText)
    }

    let call: PluginCall
    /// False if running the call again would repeat what the user agreed to once.
    private let canReload: Bool
    private(set) var content: Content?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    /// Called with everything the plugin answers when it loads.
    @ObservationIgnored var onResponse: (PluginResponse) -> Void = { _ in }
    @ObservationIgnored private var process: ConfinedProcess?
    @ObservationIgnored private var nextLoad: DispatchWorkItem?
    /// Seconds between loads, as the plugin last asked for.
    @ObservationIgnored private var refresh: Double?

    /// `content` is shown until the plugin answers, if there is one from before.
    init(call: PluginCall, content: PluginContent? = nil, canReload: Bool = true) {
        self.call = call
        self.canReload = canReload
        refresh = content?.refresh
        if let content { show(content) }
    }

    var title: String {
        switch content {
        case .list(let model): model.list.title ?? call.command.name
        case .form(let model): model.form.title ?? call.command.name
        case .text(let text): text.title ?? call.command.name
        case nil: call.command.name
        }
    }

    /// For the selected entry, or the whole text.
    var actions: [PluginAction] {
        switch content {
        case .list(let model): model.selectedItem?.actions ?? []
        case .text(let text): text.actions ?? []
        case .form, nil: []
        }
    }

    func load() {
        guard canReload else { return }
        stop()
        isLoading = true
        process = call.start { [weak self] result in
            guard let self else { return }
            isLoading = false
            switch result {
            case .success(let response):
                errorMessage = nil
                if let view = response.view { show(view) }
                onResponse(response)
                refresh = response.view?.refresh
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
            // After a failure too, which may only be a lost connection.
            scheduleLoad()
        }
    }

    /// Keeps the page up to date from now on, without loading it first.
    func resume() {
        scheduleLoad()
    }

    func stop() {
        nextLoad?.cancel()
        process?.cancel()
        isLoading = false
    }

    private func show(_ newContent: PluginContent) {
        switch (newContent, content) {
        case (.list(let list), .list(let model)): model.update(list)
        case (.list(let list), _): content = .list(PluginListModel(list))
        case (.form(let form), _): content = .form(PluginFormModel(form))
        case (.text(let text), _): content = .text(text)
        }
    }

    private func scheduleLoad() {
        guard canReload, let refresh else { return }
        let next = DispatchWorkItem { [weak self] in self?.load() }
        nextLoad = next
        // A plugin that asks for less would run all the time.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(refresh, 1), execute: next)
    }
}
