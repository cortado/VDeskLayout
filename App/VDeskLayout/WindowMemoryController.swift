import AppKit
import SwiftUI
import UserNotifications
import VDeskCore

/// Runs the window memory (spec 2026-12-10 §5): reads Office every 30 s and on activation, remembers
/// what was open when an Office app quits, and restores it when Rune asks. Never acts on its own.
@MainActor
final class WindowMemoryController: ObservableObject {
    static let enabledKey = "windowMemoryEnabled"
    static let readInterval: TimeInterval = 30

    @Published private(set) var enabled: Bool
    @Published private(set) var pendingApps: [AppMemory] = []
    @Published private(set) var accessibility = false
    @Published private(set) var automation: [String: PermissionState] = [:]
    @Published private(set) var notificationsAllowed = false
    @Published private(set) var isRestoring = false
    /// True while a layout is being applied. Both switch desktops and use Dock's global drag state,
    /// so a restore must not run at the same time (set by AppModel).
    var isBusyElsewhere: () -> Bool = { false }

    private let store = WindowMemoryStore(directory: LayoutStore.defaultDirectory())
    private var memory = WindowMemory(file: WindowMemoryFile())
    private let spaces = SystemSpaceService()
    private let windowReader = AXOfficeWindowReader()
    private let documentReader = AppleEventDocumentReader()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var isReading = false
    /// Bumped when the feature is turned off, so a reading still in flight is thrown away.
    private var generation = 0
    private let notificationDelegate = NotificationDelegate()

    init() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: false])
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        notificationDelegate.controller = self
        UNUserNotificationCenter.current().delegate = notificationDelegate
        UNUserNotificationCenter.current().setNotificationCategories([NotificationDelegate.category])
        if enabled { start() }
    }

    /// Shown in the menu: the feature is on, but a permission it needs is missing.
    var needsPermission: Bool {
        guard enabled else { return false }
        if !accessibility { return true }
        return automation.values.contains { $0 == .denied || $0 == .notDetermined }
    }

    // MARK: - On / off

    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on {
            _ = OfficePermissions.accessibility(prompt: true)
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
                Task { @MainActor in self.refreshPermissions() }
            }
            requestAutomation()
            start()
        } else {
            generation += 1
            stop()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            do { try store.delete() } catch {
                Dialogs.error("Kunne ikke slette vindusminnet", detail: "\(store.fileURL.path)\n\(error)")
            }
            memory = WindowMemory(file: WindowMemoryFile())
            publish()
        }
    }

    private func start() {
        memory = WindowMemory(file: store.load())
        var running: [String: Date] = [:]
        for id in OfficeApps.bundleIDs {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                running[id] = app.launchDate ?? .distantPast
            }
        }
        if memory.reconcileAtStartup(running: running) { save() }
        publish()
        refreshPermissions()

        timer = Timer.scheduledTimer(withTimeInterval: Self.readInterval, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        let center = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, OfficeApps.bundleIDs.contains(id) else { return }
                let kind = note.name
                MainActor.assumeIsolated {
                    guard let self else { return }
                    switch kind {
                    case NSWorkspace.didLaunchApplicationNotification: self.officeLaunched(app)
                    case NSWorkspace.didTerminateApplicationNotification: self.officeTerminated(app)
                    default: self.tick()
                    }
                }
            })
        }
        tick()
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
    }

    // MARK: - Reading

    /// Reads every running Office app once, off the main thread. Skipped while a reading or a restore runs.
    func tick() {
        guard enabled, !isReading, !isRestoring else { return }
        let apps = spaces.regularApps().filter { OfficeApps.bundleIDs.contains($0.bundleID) }
        guard !apps.isEmpty else { return }
        isReading = true
        let started = generation
        let documents = documentReader, windows = windowReader, spaces = spaces
        Task {
            var readings: [(RunningApp, [ReadDocument]?)] = []
            for app in apps {
                let read = await Task.detached {
                    await OfficeReader.read(bundleID: app.bundleID, pid: app.pid, documents: documents,
                                            windows: windows, spaces: spaces)
                }.value
                readings.append((app, read))
            }
            defer { isReading = false }
            // Turned off meanwhile: never write the file again.
            guard enabled, generation == started else { return }
            var changed = false
            for (app, read) in readings where NSRunningApplication(processIdentifier: app.pid)?.isTerminated == false {
                changed = memory.applyReading(bundleID: app.bundleID, appName: app.name, documents: read, now: Date())
                    || changed
            }
            if changed { save() }
            refreshPermissions()
        }
    }

    private func officeTerminated(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier else { return }
        windowReader.forget(pid: app.processIdentifier)
        if memory.appTerminated(bundleID: id) { save() }
        publish()
    }

    private func officeLaunched(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier,
              let pending = memory.file.apps.first(where: { $0.bundleID == id && !$0.pending.isEmpty }),
              !pending.notified else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(pending.appName) ble avsluttet"
        content.body = "Gjenopprett \(pending.pending.count) \(pending.pending.count == 1 ? "dokument" : "dokumenter")?"
        content.categoryIdentifier = NotificationDelegate.categoryID
        content.userInfo = ["bundleID": id]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "restore-\(id)", content: content, trigger: nil))
        if memory.markNotified(bundleID: id) { save() }
    }

    // MARK: - Restore / forget

    func restore(bundleID: String) {
        guard !isRestoring, !isBusyElsewhere(), let app = memory.file.apps.first(where: { $0.bundleID == bundleID }),
              !app.pending.isEmpty else { return }
        isRestoring = true
        let docs = app.pending
        let restorer = WindowRestorer(spaces: spaces, windows: windowReader, opener: WorkspaceDocumentOpener(),
                                      frames: AXFrameSetter(reader: windowReader), mover: Movers.system(spaces: spaces, allowDrag: false),
                                      canReadWindows: { OfficePermissions.accessibility(prompt: false) })
        Task {
            let results = await Task.detached { await restorer.restore(docs, bundleID: bundleID) }.value
            if memory.clearPending(bundleID: bundleID) { save() }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["restore-\(bundleID)"])
            isRestoring = false
            publish()
            Dialogs.info(Self.summaryTitle(results), detail: Self.describe(results))
            tick()
        }
    }

    func forget(bundleID: String) {
        if memory.clearPending(bundleID: bundleID) { save() }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["restore-\(bundleID)"])
        publish()
    }

    // MARK: - Permissions

    func refreshPermissions() {
        accessibility = OfficePermissions.accessibility(prompt: false)
        var states: [String: PermissionState] = [:]
        for id in OfficeApps.bundleIDs where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            states[id] = OfficePermissions.automation(bundleID: id, ask: false)
        }
        automation = states
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let allowed = settings.authorizationStatus == .authorized
            Task { @MainActor in self.notificationsAllowed = allowed }
        }
    }

    /// Lets macOS ask for Automation of each running Office app that has not been decided yet. Only called when
    /// Rune turns the feature on or presses «Gi tillatelse»; never at launch or from a background reading.
    func requestAutomation() {
        let ids = OfficeApps.bundleIDs.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        Task.detached {
            for id in ids where OfficePermissions.automation(bundleID: id, ask: false) == .notDetermined {
                _ = OfficePermissions.automation(bundleID: id, ask: true)
            }
            await MainActor.run { self.refreshPermissions() }
        }
    }

    // MARK: - Helpers

    private func save() {
        guard enabled else { return }
        do { try store.save(memory.file) } catch {
            NSLog("VDeskLayout: could not save window memory: \(error)")
        }
        publish()
    }

    private func publish() { pendingApps = memory.pendingApps }

    static func summaryTitle(_ results: [RestoreResult]) -> String {
        let ok = results.filter { $0.outcome == .restored }.count
        return "Gjenopprettet \(ok) av \(results.count) \(results.count == 1 ? "dokument" : "dokumenter")"
    }

    static func describe(_ results: [RestoreResult]) -> String {
        results.map { result in
            switch result.outcome {
            case .restored: "✓ \(result.name)"
            case .openedOnly(let reason): "◐ \(result.name) – \(reason)"
            case .failed(let reason): "✗ \(result.name) – \(reason)"
            }
        }.joined(separator: "\n")
    }

    static func appLabel(_ app: AppMemory) -> String {
        let n = app.pending.count
        return "Gjenopprett \(n) \(app.appName)-\(n == 1 ? "dokument" : "dokumenter")"
    }
}

/// Handles the «Gjenopprett» / «Glem» buttons on the notification.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let categoryID = "WINDOW_MEMORY_RESTORE"
    static var category: UNNotificationCategory { UNNotificationCategory(
        identifier: categoryID,
        actions: [UNNotificationAction(identifier: "RESTORE", title: "Gjenopprett", options: [.foreground]),
                  UNNotificationAction(identifier: "FORGET", title: "Glem", options: [])],
        intentIdentifiers: []) }

    weak var controller: WindowMemoryController?

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let bundleID = response.notification.request.content.userInfo["bundleID"] as? String
        let action = response.actionIdentifier
        completionHandler()
        guard let bundleID else { return }
        Task { @MainActor in
            // Only the buttons act; clicking the notification body does nothing (the menu item stays).
            if action == "RESTORE" { self.controller?.restore(bundleID: bundleID) }
            if action == "FORGET" { self.controller?.forget(bundleID: bundleID) }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
