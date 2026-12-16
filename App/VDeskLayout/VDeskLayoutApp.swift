import SwiftUI
import VDeskCore

@main
struct VDeskLayoutApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("VDeskLayout", systemImage: "rectangle.3.group") {
            MenuContent(model: model, memory: model.windowMemory, updates: model.updates)
        }
        .menuBarExtraStyle(.menu)

        Window("Administrer oppsett", id: "manage") {
            ManageLayoutsView(model: model)
        }
        .defaultSize(width: 560, height: 420)

        Window("Diagnostikk", id: "diagnostics") {
            DiagnosticsView()
        }
        .defaultSize(width: 620, height: 520)

        Settings {
            SettingsView(model: model, memory: model.windowMemory, updates: model.updates)
        }
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel
    @ObservedObject var memory: WindowMemoryController
    @ObservedObject var updates: UpdateController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let groups = model.groups
        if let release = updates.available {
            Button("Ny versjon tilgjengelig: \(release.version) …") { updates.openRelease() }
            Divider()
        }
        Text("Skjerm: \(model.displaySet.title)")
        if model.isApplying {
            Text("Flytter vinduer …")
        } else if !model.file.layouts.isEmpty && model.lastApplied == nil {
            Text("Ingen oppsett i bruk")
        }

        ForEach(groups.matching) { layout in
            layoutButton(layout, suffix: "")
        }
        if !groups.other.isEmpty {
            Divider()
            ForEach(groups.other) { layout in
                layoutButton(layout, suffix: "  (annen skjerm)")
            }
        }
        if model.file.layouts.isEmpty { Text("Ingen oppsett ennå") }

        if !memory.pendingApps.isEmpty || memory.needsPermission {
            Divider()
        }
        ForEach(memory.pendingApps, id: \.bundleID) { app in
            Menu(WindowMemoryController.appLabel(app)) {
                Button("Gjenopprett") { memory.restore(bundleID: app.bundleID) }
                Button("Glem") { memory.forget(bundleID: app.bundleID) }
            }
            .disabled(memory.isRestoring || model.isApplying)
        }
        if memory.needsPermission {
            Button("Vindusminne trenger tillatelse …") { activate(); openSettings() }
        }

        Divider()
        Button("Lagre nåværende som nytt …") { model.saveNew() }
            .disabled(model.isApplying)
        if let last = model.lastApplied {
            Button("Oppdater «\(last.name)»") { model.updateLastApplied() }
                .disabled(model.isApplying)
        }
        Button("Administrer oppsett …") { activate(); openWindow(id: "manage") }
        Button("Diagnostikk …") { activate(); openWindow(id: "diagnostics") }
        Button("Innstillinger …") { activate(); openSettings() }
        Button("Om VDeskLayout") { activate(); AboutPanel.show() }
        Divider()
        Button("Avslutt VDeskLayout") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func layoutButton(_ layout: DeskLayout, suffix: String) -> some View {
        let mark = layout.id == model.file.lastAppliedID ? "✓ " : "    "
        return Button(mark + layout.name + suffix) { model.apply(layout) }
            .disabled(model.isApplying || memory.isRestoring)
    }

    private func activate() { NSApp.activate() }
}

/// Standard macOS About panel with version, build and a link to the public repo.
enum AboutPanel {
    static func show() {
        let link = SettingsView.repoURL
        let credits = NSMutableAttributedString(
            string: "Lagrer og bruker oppsett for apper og vinduer på virtuelle skrivebord.\n\n",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        credits.append(NSAttributedString(string: "github.com/cortado/VDeskLayout",
                                          attributes: [.link: link, .font: NSFont.systemFont(ofSize: 11)]))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        credits.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
