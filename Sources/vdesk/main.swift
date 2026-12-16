// vdesk: command-line companion to VDeskLayout, used for diagnostics and for verifying moves
// against real apps before (and alongside) the menu bar app.
//
//   vdesk doctor
//   vdesk snapshot
//   vdesk move <bundleID> <desktopNumber>
//   vdesk move --window <id> <desktopNumber>
import AppKit
import VDeskCore

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

let usage = """
usage: vdesk doctor
       vdesk snapshot
       vdesk windows <bundleID>
       vdesk spaces
       vdesk save <name> [--only <bundleID>]
       vdesk apply <name> [--launch-all] [--whole-app]
       vdesk delete <name>
       vdesk move <bundleID> <desktopNumber> [--method bridged|drag|auto]
       vdesk move --window <id> <desktopNumber> [--method bridged|drag|auto]
       vdesk office
"""

_ = NSApplication.shared
var args = Array(CommandLine.arguments.dropFirst())
var windowArgument: UInt32?
var onlyBundleID: String?
if let i = args.firstIndex(of: "--only"), i + 1 < args.count {
    onlyBundleID = args[i + 1]
    args.removeSubrange(i...(i + 1))
}
args.removeAll { $0 == "--launch-all" || $0 == "--whole-app" }
var method = "auto"
if let i = args.firstIndex(of: "--method"), i + 1 < args.count {
    method = args[i + 1]
    args.removeSubrange(i...(i + 1))
}
if let i = args.firstIndex(of: "--window"), i + 1 < args.count {
    windowArgument = UInt32(args[i + 1])
    args.removeSubrange(i...(i + 1))
}

let service = SystemSpaceService()

func desktopNumber(of window: UInt32, desktops: [SpaceInfo], fullscreen: Set<UInt64>) -> String {
    let spaces = service.spaces(ofWindow: window)
    if spaces.isEmpty { return "ikke på et skrivebord (minimert/skjult)" }
    if spaces.count > 1 { return "på alle skrivebord" }
    if fullscreen.contains(spaces[0]) { return "fullskjerm" }
    return desktops.first { $0.id == spaces[0] }.map { "skrivebord \($0.globalNumber)" } ?? "ukjent space \(spaces[0])"
}

switch args.first {
case "doctor":
    print(DiagnosticsReport.collect().text)

case "snapshot":
    let desktops = service.desktops()
    let fullscreen = service.fullscreenSpaceIDs()
    for app in service.regularApps().sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
        let windows = service.windows(pid: app.pid)
        // Hidden helper windows (Electron, Teams) have no Space; the front window that has one counts.
        let front = windows.first { !service.spaces(ofWindow: $0.id).isEmpty } ?? windows.first
        let where_ = front.map { desktopNumber(of: $0.id, desktops: desktops, fullscreen: fullscreen) } ?? "ingen vinduer"
        print("\(app.name)  [\(app.bundleID)]  →  \(where_)")
    }

case "save":
    guard args.count == 2 else { fail(usage) }
    var (layout, skipped) = Snapshotter.snapshot(name: args[1], spaces: service, now: Date())
    if let only = onlyBundleID {
        layout.entries = layout.entries.filter { $0.bundleID == only }
        skipped = []
    }
    do {
        _ = try LayoutStore(directory: LayoutStore.defaultDirectory()).add(layout)
    } catch {
        fail("Kunne ikke lagre: \(error)")
    }
    for entry in layout.entries {
        let perWindow = entry.windows.map { "\($0.windowID)→\($0.desktop.globalNumber)" }.joined(separator: " ")
        print("\(entry.appName) → skrivebord \(entry.desktop.globalNumber)  [\(perWindow)]")
    }
    for skip in skipped { print("hoppet over: \(skip.appName) (\(skip.reason.rawValue))") }

case "apply":
    guard args.count == 2 else { fail(usage) }
    let store = LayoutStore(directory: LayoutStore.defaultDirectory())
    let file: LayoutFile
    do { file = try store.load() } catch { fail("Kunne ikke lese oppsett: \(error)") }
    guard let layout = file.layouts.first(where: { $0.name.caseInsensitiveCompare(args[1]) == .orderedSame }) else {
        fail("Fant ikke oppsettet «\(args[1])»")
    }
    let trusted = OfficePermissions.accessibility(prompt: false)
    let engine = LayoutEngine(spaces: service, mover: Movers.system(spaces: service), launcher: SystemAppLauncher(),
                              frames: trusted ? AXFrameSetter(reader: AXOfficeWindowReader()) : nil,
                              framesOffReason: "mangler Tilgjengelighet")
    let plan = engine.plan(layout)
    let launchAll = CommandLine.arguments.contains("--launch-all")
    if !launchAll { for planned in plan.toLaunch { print("kjører ikke (bruk --launch-all): \(planned.entry.appName)") } }
    let mode: WindowMode = CommandLine.arguments.contains("--whole-app") ? .wholeApp : .perWindow
    let summary = await engine.apply(plan, launch: launchAll ? Set(plan.toLaunch.map(\.entry.bundleID)) : [], mode: mode)
    _ = try? store.markApplied(id: layout.id, displays: service.currentDisplaySet())
    print(summary.headline)
    for result in summary.results { print("  \(result.appName): \(result.outcome)\(result.launched ? " (startet)" : "")") }
    for item in summary.unresolved { print("  \(item.entry.appName): \(item.reason)") }
    for name in summary.dockBindingWarnings { print("  advarsel: \(name) er tilordnet et skrivebord i Dock") }

case "delete":
    guard args.count == 2 else { fail(usage) }
    let store = LayoutStore(directory: LayoutStore.defaultDirectory())
    guard let layout = (try? store.load())?.layouts.first(where: { $0.name.caseInsensitiveCompare(args[1]) == .orderedSame }),
          (try? store.delete(id: layout.id)) != nil else { fail("Fant ikke oppsettet «\(args[1])»") }
    print("Slettet «\(layout.name)»")

case "spaces":
    // Machine-readable: "<spaceID> <desktopNumber>" for every normal desktop.
    for desktop in service.desktops() { print("\(desktop.id) \(desktop.globalNumber)") }

case "windows":
    // Machine-readable: "<windowID> <desktopNumber> <spaceID>" for each window of the app on one normal desktop.
    // The space ID is stable while desktops are reordered; the number is not.
    guard args.count == 2 else { fail(usage) }
    let desktops = service.desktops()
    for app in service.regularApps() where app.bundleID == args[1] {
        for window in service.windows(pid: app.pid) {
            let spaces = service.spaces(ofWindow: window.id)
            if spaces.count == 1, let desktop = desktops.first(where: { $0.id == spaces[0] }) {
                print("\(window.id) \(desktop.globalNumber) \(desktop.id)")
            }
        }
    }

case "move":
    let rest = Array(args.dropFirst())
    guard let numberText = rest.last, let number = Int(numberText) else { fail(usage) }
    guard let target = service.desktops().first(where: { $0.globalNumber == number }) else {
        fail("Skrivebord \(number) finnes ikke (det er \(service.desktops().count))")
    }
    let windows: [WindowInfo]
    if let windowArgument {
        windows = [WindowInfo(id: windowArgument, pid: 0)]
    } else {
        guard rest.count == 2 else { fail(usage) }
        let pids = service.regularApps().filter { $0.bundleID == rest[0] }.map(\.pid)
        if pids.isEmpty { fail("\(rest[0]) kjører ikke") }
        // Space-less windows are hidden helpers or minimized; they are not moved.
        windows = pids.flatMap { service.windows(pid: $0) }.filter { !service.spaces(ofWindow: $0.id).isEmpty }
        if windows.isEmpty { fail("\(rest[0]) har ingen vinduer") }
    }
    let mover: WindowMoving
    switch method {
    case "bridged": mover = BridgedMover(spaces: service)
    case "dock": mover = DockMover(spaces: service)
    case "drag": mover = DragMover(spaces: service)
    case "auto": mover = Movers.system(spaces: service)
    default: fail("--method er bridged, dock, drag eller auto")
    }
    var failures = 0
    for window in windows {
        let outcome = await mover.move(window: window.id, to: target)
        if case .failed = outcome { failures += 1 }
        print("vindu \(window.id) → skrivebord \(number): \(outcome)")
    }
    await mover.finish()
    exit(failures == 0 ? 0 : 1)

case "office":
    // Dev tool: may show the Accessibility and Automation dialogs.
    print("Tilgjengelighet: \(OfficePermissions.accessibility(prompt: true) ? "ja" : "NEI")")
    let documents = AppleEventDocumentReader(allowPrompt: { _ in true })
    let windows = AXOfficeWindowReader()
    for bundleID in OfficeApps.bundleIDs {
        guard let app = service.regularApps().first(where: { $0.bundleID == bundleID }) else {
            print("\n\(bundleID): kjører ikke"); continue
        }
        print("\n\(app.name) (pid \(app.pid)), Automatisering: \(OfficePermissions.automation(bundleID: bundleID, ask: false).rawValue)")
        for pass in ["første (full skanning)", "andre (hurtigbuffer)"] {
            let start = Date()
            let read = await OfficeReader.read(bundleID: bundleID, pid: app.pid, documents: documents,
                                               windows: windows, spaces: service)
            print("  lesing \(pass): \(Int(Date().timeIntervalSince(start) * 1000)) ms")
            if pass.hasPrefix("andre") { continue }
            guard let read else { print("  lesing feilet (tillatelse eller tidsavbrudd)"); continue }
            for doc in read {
                let place = doc.placement.map {
                    "skrivebord \($0.desktop.globalNumber), \(Int($0.frame.x)),\(Int($0.frame.y)) \(Int($0.frame.width))×\(Int($0.frame.height))"
                } ?? "ingen plassering"
                print("  \(doc.name)  →  \(place)\n    \(doc.fullName)")
            }
        }
    }

default:
    fail(usage)
}
