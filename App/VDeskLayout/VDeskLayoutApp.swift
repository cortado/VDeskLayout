import SwiftUI
import VDeskCore

@main
struct VDeskLayoutApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("VDeskLayout", systemImage: "rectangle.3.group") {
            MenuContent(model: model)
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
            SettingsView(model: model)
        }
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let groups = model.groups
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
        Divider()
        Button("Avslutt VDeskLayout") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func layoutButton(_ layout: DeskLayout, suffix: String) -> some View {
        let mark = layout.id == model.file.lastAppliedID ? "✓ " : "    "
        return Button(mark + layout.name + suffix) { model.apply(layout) }
            .disabled(model.isApplying)
    }

    private func activate() { NSApp.activate() }
}
