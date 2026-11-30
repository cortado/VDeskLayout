import SwiftUI
import VDeskCore

struct ManageLayoutsView: View {
    @ObservedObject var model: AppModel
    @State private var selection: DeskLayout.ID?

    var body: some View {
        HSplitView {
            List(model.file.layouts, selection: $selection) { layout in
                VStack(alignment: .leading) {
                    Text(layout.name)
                    Text("\(layout.displaySet.title) · \(layout.savedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 220)

            VStack(alignment: .leading, spacing: 12) {
                if let layout = model.file.layouts.first(where: { $0.id == selection }) {
                    HStack {
                        Button("Gi nytt navn …") { model.rename(layout) }
                        Button("Slett …", role: .destructive) { model.delete(layout) }
                        Spacer()
                        Button("Bruk") { model.apply(layout) }
                    }
                    ScrollView {
                        Text(AppModel.describe(layout))
                            .font(.system(.body, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                } else {
                    Text("Velg et oppsett").foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding()
            .frame(minWidth: 300)
        }
        .onAppear { model.refresh() }
    }
}

struct DiagnosticsView: View {
    @State private var report = DiagnosticsReport.collect().text

    var body: some View {
        VStack(alignment: .leading) {
            ScrollView {
                Text(report)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Oppdater") { report = DiagnosticsReport.collect().text }
                Button("Kopier") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report, forType: .string)
                }
                Spacer()
                Button("Åpne Tilgjengelighet …") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            }
        }
        .padding()
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @AppStorage(SettingKey.windowMode) private var windowMode = WindowMode.perWindow.rawValue
    @AppStorage(SettingKey.launchPolicy) private var launchPolicy = LaunchPolicy.ask.rawValue
    @AppStorage(SettingKey.allowDrag) private var allowDrag = true

    var body: some View {
        Form {
            Picker("Vindusplassering", selection: $windowMode) {
                Text("Per vindu").tag(WindowMode.perWindow.rawValue)
                Text("Hele appen samlet").tag(WindowMode.wholeApp.rawValue)
            }
            Text("Per vindu: hvert vindu tilbake til sitt skrivebord. Gjelder til appen startes på nytt; nye vinduer går til appens hovedskrivebord.")
                .font(.caption).foregroundStyle(.secondary)

            Picker("Apper som ikke kjører", selection: $launchPolicy) {
                Text("Spør hver gang").tag(LaunchPolicy.ask.rawValue)
                Text("Start alltid").tag(LaunchPolicy.always.rawValue)
                Text("Start aldri").tag(LaunchPolicy.never.rawValue)
            }

            Toggle("Reserve-flytting med musetriks", isOn: $allowDrag)
            Text("Brukes bare når vanlig flytting feiler. Krever Tilgjengelighet, og tar kort over mus og skjerm.")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("Start ved innlogging", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.launchAtLogin = $0 }))
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding()
    }
}
