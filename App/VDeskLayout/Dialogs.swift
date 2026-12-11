import AppKit
import VDeskCore

/// Modal AppKit dialogs. A menu bar app has no window of its own, so it activates itself first.
@MainActor
enum Dialogs {
    private static func alert(_ title: String, _ detail: String, style: NSAlert.Style = .informational) -> NSAlert {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.alertStyle = style
        return alert
    }

    static func info(_ title: String, detail: String) {
        alert(title, detail).runModal()
    }

    static func error(_ title: String, detail: String) {
        alert(title, detail, style: .warning).runModal()
    }

    static func confirm(_ title: String, detail: String, action: String) -> Bool {
        let a = alert(title, detail)
        a.addButton(withTitle: action)
        a.addButton(withTitle: "Avbryt")
        return a.runModal() == .alertFirstButtonReturn
    }

    static func askName(title: String, defaultName: String) -> String? {
        let a = alert(title, "Navn på oppsettet, f.eks. «Pult – kundearbeid».")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = defaultName
        a.accessoryView = field
        a.addButton(withTitle: "Lagre")
        a.addButton(withTitle: "Avbryt")
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    /// Checklist of apps that are not running, all checked. nil = cancelled.
    static func confirmLaunch(layout: DeskLayout, plan: ApplyPlan) -> Set<String>? {
        let a = alert("Bruk «\(layout.name)»", "Disse appene kjører ikke og startes:")
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        var boxes: [(NSButton, String)] = []
        for planned in plan.toLaunch {
            let box = NSButton(checkboxWithTitle: "\(planned.entry.appName)  →  Skrivebord \(planned.target.globalNumber)",
                               target: nil, action: nil)
            box.state = .on
            stack.addArrangedSubview(box)
            boxes.append((box, planned.entry.bundleID))
        }
        stack.frame = NSRect(x: 0, y: 0, width: 320, height: CGFloat(boxes.count) * 24)
        a.accessoryView = stack
        a.addButton(withTitle: "Start og flytt")
        a.addButton(withTitle: "Avbryt")
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        return Set(boxes.filter { $0.0.state == .on }.map(\.1))
    }

    static func summary(layout: DeskLayout, summary: ApplySummary) {
        var lines: [String] = []
        for result in summary.results {
            switch result.outcome {
            case .ok: lines.append("✓ \(result.appName)\(result.launched ? " (startet)" : "")")
            case .failed(let reason): lines.append("✗ \(result.appName) – \(reason)")
            case .skipped(let reason): lines.append("– \(result.appName) – \(reason)")
            }
        }
        for item in summary.unresolved { lines.append("✗ \(item.entry.appName) – \(item.reason)") }
        if summary.framedCount > 0 {
            lines.append("")
            lines.append("\(summary.framedCount) \(summary.framedCount == 1 ? "vindu" : "vinduer") fikk størrelse og posisjon")
        } else if let note = summary.frameNote {
            lines.append("")
            lines.append("Størrelse ikke satt: \(note)")
        }
        if !summary.dockBindingWarnings.isEmpty {
            lines.append("")
            lines.append("Tilordnet et fast skrivebord i Dock (kan flytte seg tilbake): "
                         + summary.dockBindingWarnings.joined(separator: ", "))
            lines.append("Fjern med: høyreklikk i Dock → Valg → Tilordne til → Ingen.")
        }
        if MissionControlSettings.autoRearrangeIsOn() {
            lines.append("")
            lines.append("⚠️ " + MissionControlSettings.warning)
        }
        let failed = summary.results.contains { if case .failed = $0.outcome { true } else { false } }
            || !summary.unresolved.isEmpty
        alert("«\(layout.name)»: \(summary.headline)", lines.joined(separator: "\n"),
              style: failed ? .warning : .informational).runModal()
    }
}
