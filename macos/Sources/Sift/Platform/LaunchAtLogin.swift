import ServiceManagement

/// Sift's entry in System Settings → General → Login Items. macOS stores it,
/// so there is no setting of our own that could disagree with it.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
