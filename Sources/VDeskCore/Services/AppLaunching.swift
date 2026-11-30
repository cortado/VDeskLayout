import AppKit

public protocol AppLaunching: Sendable {
    /// Starts the app without activating it. Throws if it is not installed or fails to start.
    func launch(bundleID: String) async throws
}

public struct SystemAppLauncher: AppLaunching {
    public struct NotInstalled: Error {}

    public init() {}

    public func launch(bundleID: String) async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { throw NotInstalled() }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}

/// macOS's own "Assign To → This Desktop" choices from the Dock, which can fight our moves.
public enum DockBindings {
    /// Lower-cased bundle IDs with a Dock desktop assignment.
    public static func boundBundleIDs() -> Set<String> {
        CFPreferencesAppSynchronize("com.apple.spaces" as CFString)
        guard let bindings = CFPreferencesCopyAppValue("app-bindings" as CFString, "com.apple.spaces" as CFString)
            as? [String: Any] else { return [] }
        return Set(bindings.keys.map { $0.lowercased() })
    }
}

/// Mission Control's "Automatically rearrange Spaces based on most recent use" (com.apple.dock mru-spaces).
/// When on, desktops change order as the user switches, so desktop numbers in layouts drift.
public enum MissionControlSettings {
    /// Missing means the macOS default, which is on.
    public static func autoRearrange(fromDockValue value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? true
    }

    public static func autoRearrangeIsOn() -> Bool {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        return autoRearrange(fromDockValue: CFPreferencesCopyAppValue("mru-spaces" as CFString, "com.apple.dock" as CFString))
    }

    public static let warning = "«Ordne Spaces automatisk basert på nyligste bruk» er på. Skrivebordene bytter da rekkefølge når du bytter skrivebord, og oppsettene treffer feil. Slå den av i Systeminnstillinger → Skrivebord og Dock → Mission Control."
}
