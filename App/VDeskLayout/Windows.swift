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
    static let repoURL = URL(string: "https://github.com/cortado/VDeskLayout")!
    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (build \(build))"
    }

    @ObservedObject var model: AppModel
    @ObservedObject var memory: WindowMemoryController
    @ObservedObject var updates: UpdateController
    @AppStorage(SettingKey.windowMode) private var windowMode = WindowMode.perWindow.rawValue
    @AppStorage(SettingKey.launchPolicy) private var launchPolicy = LaunchPolicy.ask.rawValue
    @AppStorage(SettingKey.allowDrag) private var allowDrag = true
    @AppStorage(SettingKey.restoreFrames) private var restoreFrames = true
    @State private var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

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

            Toggle("Sett størrelse og posisjon", isOn: $restoreFrames)
            Text("Gir vinduene samme størrelse og plassering som da oppsettet ble lagret, når skjermene er de samme. Krever Tilgjengelighet. Oppsett lagret før versjon 2.0 må oppdateres én gang.")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                Text((reduceMotion ? "✓ " : "") + "Reduser bevegelse (macOS): " + (reduceMotion ? "på" : "av"))
                Spacer()
                Button("Åpne innstillinger …") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?Seeing_Display")!)
                }
            }
            Text("Fra macOS 27.3 ser du skjermen bytte skrivebord når vinduer flyttes. Med «Reduser bevegelse» på (Tilgjengelighet → Skjerm) toner byttene over i stedet for å skli. macOS lar ikke andre apper endre denne innstillingen.")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("Reserve-flytting med musetriks", isOn: $allowDrag)
            Text("Brukes bare når vanlig flytting feiler. Krever Tilgjengelighet, og tar kort over mus og skjerm.")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("Start ved innlogging", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.launchAtLogin = $0 }))
            Section("Vindusminne") {
                Toggle("Husk Office-vinduer (beta)", isOn: Binding(
                    get: { memory.enabled },
                    set: { memory.setEnabled($0) }))
                Text("Husker hvilke Word-, Excel- og PowerPoint-dokumenter som er åpne og hvor vinduene ligger, så du kan gjenopprette dem etter at appen er avsluttet. Krever Tilgjengelighet og Automatisering.")
                    .font(.caption).foregroundStyle(.secondary)
                if memory.enabled {
                    permissionRow("Tilgjengelighet", ok: memory.accessibility, pane: "Privacy_Accessibility")
                    permissionRow("Automatisering (\(automationSummary))",
                                  ok: !memory.automation.values.contains { $0 != .granted },
                                  pane: "Privacy_Automation")
                    if memory.automation.values.contains(.notDetermined) {
                        Button("Gi tillatelse til Automatisering …") { memory.requestAutomation() }
                    }
                    permissionRow("Varsler", ok: memory.notificationsAllowed, pane: nil)
                }
            }
            Section("Om") {
                LabeledContent("Versjon", value: Self.versionText)
                Toggle("Se etter nye versjoner", isOn: Binding(get: { updates.enabled }, set: { updates.setEnabled($0) }))
                Text("Spør GitHub én gang i døgnet om det finnes en nyere versjon, og viser det øverst i menyen. Ingen opplysninger om deg eller Macen sendes, og ingenting lastes ned eller installeres av seg selv.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Se etter nå") { updates.checkNow() }
                    if updates.available != nil { Button("Åpne nedlastingssiden …") { updates.openRelease() } }
                    Spacer()
                }
                if !updates.status.isEmpty { Text(updates.status).font(.caption).foregroundStyle(.secondary) }
                Link("VDeskLayout på GitHub", destination: Self.repoURL)
                Link("Rapporter feil eller ønsker", destination: Self.repoURL.appending(path: "issues"))
            }
        }
        .formStyle(.grouped)
        .onAppear {
            memory.refreshPermissions()
            reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in
            reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        .frame(width: 460)
        .padding()
    }

    private var automationSummary: String {
        let names = ["com.microsoft.Word": "Word", "com.microsoft.Excel": "Excel", "com.microsoft.Powerpoint": "PowerPoint"]
        let running = OfficeApps.bundleIDs.filter { memory.automation[$0] != nil }
        return running.isEmpty ? "ingen Office-app kjører" : running.compactMap { names[$0] }.joined(separator: ", ")
    }

    @ViewBuilder
    private func permissionRow(_ title: String, ok: Bool, pane: String?) -> some View {
        HStack {
            Text((ok ? "✓ " : "✗ ") + title)
            Spacer()
            Button("Åpne innstillinger …") {
                let anchor = pane.map { "com.apple.preference.security?\($0)" } ?? "com.apple.Notifications-Settings.extension"
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(anchor)")!)
            }
        }
    }
}
