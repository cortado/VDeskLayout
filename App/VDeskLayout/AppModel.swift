import AppKit
import ServiceManagement
import SwiftUI
import VDeskCore

/// VDeskCore.Layout, renamed in the app because SwiftUI has its own `Layout` protocol.
typealias DeskLayout = VDeskCore.Layout

/// Settings keys (UserDefaults). See spec §5.3b.
enum SettingKey {
    static let windowMode = "windowMode"
    static let launchPolicy = "launchPolicy"
    static let allowDrag = "allowDrag"
    static let restoreFrames = "restoreFrames"
}

/// Owns the store and the engine; every menu action goes through here.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var file = LayoutFile()
    @Published private(set) var displaySet = DisplaySet([])
    @Published private(set) var isApplying = false

    /// Office window memory (v2-beta), off by default.
    let windowMemory = WindowMemoryController()
    let updates = UpdateController()

    private let store = LayoutStore(directory: LayoutStore.defaultDirectory())
    private let spaces = SystemSpaceService()
    /// Kept between applies so each app's windows are scanned once, not on every apply.
    private let windowReader = AXOfficeWindowReader()
    private var screenObserver: NSObjectProtocol?
    private var reportedCorruptFile: URL?

    init() {
        UserDefaults.standard.register(defaults: [
            SettingKey.windowMode: WindowMode.perWindow.rawValue,
            SettingKey.launchPolicy: LaunchPolicy.ask.rawValue,
            SettingKey.allowDrag: true,
            SettingKey.restoreFrames: true,
        ])
        windowMemory.isBusyElsewhere = { [weak self] in self?.isApplying ?? false }
        refresh()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    var groups: LayoutGroups { LayoutGrouping.group(file.layouts, current: displaySet) }
    var lastApplied: DeskLayout? { file.layouts.first { $0.id == file.lastAppliedID } }

    func refresh() {
        displaySet = spaces.currentDisplaySet()
        // A screen change during a dialog (e.g. the summary) must not stack a second one on top:
        // try again once the dialog is closed.
        if NSApp.modalWindow != nil {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.refresh()
            }
            return
        }
        do {
            // Shows ✓ only for a layout applied on these displays, with no display change since.
            file = try store.clearAppliedIfDisplaysChanged(current: displaySet)
        } catch {
            Dialogs.error("Kunne ikke lese oppsettene", detail: "\(store.fileURL.path)\n\(error)")
        }
        if let aside = store.recoveredCorruptFile, aside != reportedCorruptFile {
            reportedCorruptFile = aside
            Dialogs.error("layouts.json kunne ikke leses",
                          detail: "Forrige versjon (layouts.json.bak) brukes i stedet. Den ødelagte filen er tatt vare på som\n\(aside.path)")
        }
    }

    // MARK: - Save / update

    func saveNew() {
        guard !isApplying else { return }
        guard let name = Dialogs.askName(title: "Lagre nåværende oppsett", defaultName: "") else { return }
        let (layout, skipped) = Snapshotter.snapshot(name: name, spaces: spaces, now: Date())
        guard perform({ try store.add(layout) }) else { return }
        // What was just saved is what is on screen now, so it is the layout in use.
        perform { try store.markApplied(id: layout.id, displays: layout.displaySet) }
        let rearrangeNote = MissionControlSettings.autoRearrangeIsOn() ? "\n\n⚠️ " + MissionControlSettings.warning : ""
        Dialogs.info("«\(layout.name.trimmingCharacters(in: .whitespaces))» er lagret",
                     detail: Self.describe(layout) + Self.describe(skipped) + rearrangeNote)
    }

    func updateLastApplied() {
        guard !isApplying, let target = lastApplied,
              Dialogs.confirm("Oppdatere «\(target.name)»?",
                              detail: "Oppsettet overskrives med hvor appene ligger nå.", action: "Oppdater")
        else { return }
        let (snapshot, skipped) = Snapshotter.snapshot(name: target.name, spaces: spaces, now: Date())
        guard perform({ try store.replaceContents(id: target.id, with: snapshot) }) else { return }
        perform { try store.markApplied(id: target.id, displays: snapshot.displaySet) }
        Dialogs.info("«\(target.name)» er oppdatert", detail: Self.describe(snapshot) + Self.describe(skipped))
    }

    func rename(_ layout: DeskLayout) {
        guard let name = Dialogs.askName(title: "Gi nytt navn", defaultName: layout.name) else { return }
        perform { try store.rename(id: layout.id, to: name) }
    }

    func delete(_ layout: DeskLayout) {
        guard Dialogs.confirm("Slette «\(layout.name)»?", detail: "Dette kan ikke angres.", action: "Slett") else { return }
        perform { try store.delete(id: layout.id) }
    }

    // MARK: - Apply

    func apply(_ layout: DeskLayout) {
        // A window-memory restore also switches desktops; never run both at once.
        guard !isApplying, !windowMemory.isRestoring else { return }
        if !layout.displaySet.sameDisplays(as: displaySet) {
            guard Dialogs.confirm(
                "Bruke «\(layout.name)» på denne skjermen?",
                detail: "Oppsettet er lagret for \(layout.displaySet.title), men nå er \(displaySet.title) koblet til. "
                    + "Appene legges på skrivebordene med samme nummer, og noen kan bli hoppet over.",
                action: "Bruk likevel")
            else { return }
        }
        let defaults = UserDefaults.standard
        let mode = WindowMode(rawValue: defaults.string(forKey: SettingKey.windowMode) ?? "") ?? .perWindow
        let policy = LaunchPolicy(rawValue: defaults.string(forKey: SettingKey.launchPolicy) ?? "") ?? .ask
        let allowDrag = defaults.bool(forKey: SettingKey.allowDrag)

        // Saved frames need Accessibility; never prompt here, only report why frames were not set.
        let wantsFrames = defaults.bool(forKey: SettingKey.restoreFrames)
        let trusted = OfficePermissions.accessibility(prompt: false)
        let frames: FrameSetting? = wantsFrames && trusted ? AXFrameSetter(reader: windowReader) : nil
        let framesOffReason = wantsFrames ? "mangler Tilgjengelighet" : "slått av i Innstillinger"
        let engine = LayoutEngine(spaces: spaces, mover: Movers.system(spaces: spaces, allowDrag: allowDrag),
                                  launcher: SystemAppLauncher(), frames: frames, framesOffReason: framesOffReason)
        let plan = engine.plan(layout)
        let selected: Set<String>
        if let preselected = policy.preselected(plan) {
            selected = preselected
        } else {
            guard let chosen = Dialogs.confirmLaunch(layout: layout, plan: plan) else { return }
            selected = chosen
        }

        isApplying = true
        Task {
            let summary = await engine.apply(plan, launch: selected, mode: mode)
            isApplying = false
            let displays = spaces.currentDisplaySet()
            perform { try store.markApplied(id: layout.id, displays: displays) }
            Dialogs.summary(layout: layout, summary: summary)
        }
    }

    // MARK: - Settings

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                Dialogs.error("Kunne ikke endre «Start ved innlogging»", detail: "\(error)")
            }
            objectWillChange.send()
        }
    }

    // MARK: - Helpers

    /// Runs a store change; shows an error and returns false if it failed.
    @discardableResult
    private func perform(_ change: () throws -> LayoutFile) -> Bool {
        do {
            file = try change()
            return true
        } catch StoreError.duplicateName(let name) {
            Dialogs.error("Navnet «\(name)» er allerede i bruk", detail: "Velg et annet navn.")
        } catch StoreError.emptyName {
            Dialogs.error("Navnet kan ikke være tomt", detail: "")
        } catch {
            Dialogs.error("Kunne ikke lagre", detail: "\(error)")
        }
        return false
    }

    static func describe(_ layout: DeskLayout) -> String {
        layout.entries.map { entry in
            let extra = Set(entry.windows.map(\.desktop.globalNumber)).subtracting([entry.desktop.globalNumber])
            let others = extra.isEmpty ? "" : " (vinduer også på \(extra.sorted().map(String.init).joined(separator: ", ")))"
            return "\(entry.appName) → skrivebord \(entry.desktop.globalNumber)\(others)"
        }.joined(separator: "\n")
    }

    static func describe(_ skipped: [SkippedApp]) -> String {
        guard !skipped.isEmpty else { return "" }
        let reasons: [SkipReason: String] = [
            .noWindow: "ingen vinduer", .notOnDesktop: "minimert eller skjult",
            .fullscreen: "fullskjerm", .allDesktops: "på alle skrivebord",
        ]
        return "\n\nHoppet over:\n" + skipped.map { "\($0.appName) – \(reasons[$0.reason] ?? "")" }.joined(separator: "\n")
    }
}
