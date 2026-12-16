import AppKit
import VDeskCore

/// Checks GitHub for a newer release at launch and then daily (setting "checkForUpdates", default on).
/// Only shows a menu item linking to the release page; never downloads or installs anything.
@MainActor
final class UpdateController: ObservableObject {
    static let enabledKey = "checkForUpdates"
    private static let lastCheckKey = "lastUpdateCheck"

    @Published private(set) var available: ReleaseInfo?
    @Published private(set) var status = ""
    @Published private(set) var enabled: Bool
    private var timer: Timer?

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    init() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        // Hourly tick; the actual GitHub call happens at most once a day.
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        checkIfDue()
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on { checkIfDue() } else { available = nil; status = "" }
    }

    func checkIfDue() {
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date
        guard enabled, UpdateCheck.isDue(lastCheck: last) else { return }
        checkNow()
    }

    func checkNow() {
        status = "Ser etter oppdateringer …"
        let current = Self.currentVersion
        Task {
            let release = await UpdateCheck.newerRelease(than: current)
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
            available = release
            let time = Date().formatted(date: .abbreviated, time: .shortened)
            status = release.map { "Versjon \($0.version) er tilgjengelig (sjekket \(time))" }
                ?? "Du har siste versjon, eller GitHub svarte ikke (sjekket \(time))"
        }
    }

    func openRelease() {
        if let url = available?.url { NSWorkspace.shared.open(url) }
    }
}
