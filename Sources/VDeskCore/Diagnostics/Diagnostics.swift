import ApplicationServices

/// What VDeskLayout can see and do on this Mac right now. Shown in the app and by `vdesk doctor`.
public struct DiagnosticsReport: Sendable {
    public var symbols: [String: Bool]
    public var symbolOrder: [String]
    public var bridgedAvailable: Bool
    public var accessibilityTrusted: Bool
    public var autoRearrangeSpaces: Bool
    public var displaySet: DisplaySet
    public var desktops: [SpaceInfo]
    /// "Switch to Desktop N" shortcut per desktop number: true = enabled, false = defined but off.
    /// Desktops with no shortcut are absent.
    public var hotKeys: [Int: Bool]

    public static func collect() -> DiagnosticsReport {
        let service = SystemSpaceService()
        let status = SkyLightBridge.symbolStatus
        let desktops = service.desktops()
        var hotKeys: [Int: Bool] = [:]
        for desktop in desktops {
            if let key = SkyLightBridge.desktopHotKey(number: desktop.globalNumber) {
                hotKeys[desktop.globalNumber] = SkyLightBridge.isHotKeyEnabled(key.symbolic)
            }
        }
        return DiagnosticsReport(
            symbols: Dictionary(uniqueKeysWithValues: status.map { ($0.name, $0.found) }),
            symbolOrder: status.map(\.name),
            bridgedAvailable: SkyLightBridge.bridgedMoveAvailable,
            accessibilityTrusted: AXIsProcessTrusted(),
            autoRearrangeSpaces: MissionControlSettings.autoRearrangeIsOn(),
            displaySet: service.currentDisplaySet(),
            desktops: desktops,
            hotKeys: hotKeys)
    }

    public var text: String {
        var lines: [String] = []
        let order = Movers.order(allowDrag: true)
        lines.append("Bridged-flytting: \(!bridgedAvailable ? "MANGLER" : order.contains(.bridged) ? "tilgjengelig" : "blokkert av macOS (27.3 og nyere)")")
        lines.append("Dock-flytting: \(SkyLightBridge.dockDragAvailable ? "tilgjengelig" : "MANGLER")")
        lines.append("Rekkefølge: \(order.map { "\($0)" }.joined(separator: " → "))")
        lines.append("Tilgjengelighet: \(accessibilityTrusted ? "gitt" : "ikke gitt (trengs bare for reserve-flytting)")")
        lines.append("Skjermer: \(displaySet.title)")
        lines.append("Automatisk omorganisering av Spaces: \(autoRearrangeSpaces ? "PÅ – " + MissionControlSettings.warning : "av")")
        lines.append("Private funksjoner:")
        for name in symbolOrder { lines.append("  \(symbols[name] == true ? "ok     " : "MANGLER") \(name)") }
        lines.append("Skrivebord:")
        for desktop in desktops {
            let display = displaySet.displays.first {
                $0.uuid.caseInsensitiveCompare(desktop.displayUUID) == .orderedSame
            }?.name ?? desktop.displayUUID
            let key: String
            switch hotKeys[desktop.globalNumber] {
            case true?: key = "snarvei på"
            case false?: key = "snarvei av"
            case nil: key = "ingen snarvei"
            }
            lines.append("  Skrivebord \(desktop.globalNumber) (\(display) nr. \(desktop.indexOnDisplay)) – \(key)")
        }
        return lines.joined(separator: "\n")
    }
}
