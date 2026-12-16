// SkyLightBridge: every private macOS call VDeskLayout makes lives in this file, and nowhere else.
//
// Symbols are resolved at run time (dlsym / objc_getClass), so a symbol Apple removes makes the
// matching function return nil/false/[] instead of crashing. Diagnostics reports what is missing.
//
// Adapted from spacemove (https://github.com/leeovery/spacemove), helper/main.swift,
// MIT License, © Lee Overy. See THIRD_PARTY_LICENSES.

import ApplicationServices
import CoreGraphics
import Foundation
import ObjectiveC

private let libraryPaths: [String] = [
    "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
    "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
]
// Written once at load time, then only read.
nonisolated(unsafe) private let libraryHandles: [UnsafeMutableRawPointer] =
    libraryPaths.compactMap { dlopen($0, RTLD_LAZY) } + [UnsafeMutableRawPointer(bitPattern: -2)!]  // RTLD_DEFAULT

private func resolve<T>(_ names: [String], as _: T.Type) -> T? {
    for name in names {
        for handle in libraryHandles {
            if let pointer = dlsym(handle, name) { return unsafeBitCast(pointer, to: T.self) }
        }
    }
    return nil
}

private typealias ConnectionFn = @convention(c) () -> Int32
private typealias CopyDisplaySpacesFn = @convention(c) (Int32) -> UnsafeRawPointer?
private typealias ActiveSpaceFn = @convention(c) (Int32) -> UInt64
private typealias CopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> UnsafeRawPointer?
private typealias HotKeyValueFn = @convention(c) (Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> Int32
private typealias HotKeyEnabledFn = @convention(c) (Int32) -> Bool
private typealias SetHotKeyEnabledFn = @convention(c) (Int32, Bool) -> Int32
private typealias AXWindowIDFn = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> AXError
private typealias DockDragFn = @convention(c) (Int32, UInt32) -> Int32
private typealias AXRemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

private typealias MsgSendObject = @convention(c) (UnsafeRawPointer, Selector) -> UnsafeRawPointer?
private typealias MsgSendInitWindows = @convention(c) (UnsafeRawPointer, Selector, UnsafeRawPointer, UInt64) -> UnsafeRawPointer?
private typealias MsgSendVoid = @convention(c) (UnsafeRawPointer, Selector) -> Void

enum SkyLightBridge {
    private static let mainConnection = resolve(["SLSMainConnectionID", "CGSMainConnectionID"], as: ConnectionFn.self)
    private static let copyDisplaySpaces = resolve(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"], as: CopyDisplaySpacesFn.self)
    private static let activeSpaceFn = resolve(["SLSGetActiveSpace", "CGSGetActiveSpace"], as: ActiveSpaceFn.self)
    private static let copySpacesForWindows = resolve(["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"], as: CopySpacesForWindowsFn.self)
    private static let hotKeyValue = resolve(["CGSGetSymbolicHotKeyValue", "SLSGetSymbolicHotKeyValue"], as: HotKeyValueFn.self)
    private static let hotKeyEnabled = resolve(["CGSIsSymbolicHotKeyEnabled", "SLSIsSymbolicHotKeyEnabled"], as: HotKeyEnabledFn.self)
    private static let setHotKeyEnabledFn = resolve(["CGSSetSymbolicHotKeyEnabled", "SLSSetSymbolicHotKeyEnabled"], as: SetHotKeyEnabledFn.self)
    private static let axWindowIDFn = resolve(["_AXUIElementGetWindow"], as: AXWindowIDFn.self)
    private static let axRemoteTokenFn = resolve(["_AXUIElementCreateWithRemoteToken"], as: AXRemoteTokenFn.self)
    private static let dockDragFn = resolve(["CoreDockSendDragWindowMessage"], as: DockDragFn.self)

    private static let bridgedClassName = "SLSBridgedMoveWindowsToManagedSpaceOperation"
    private static let performSelector = NSSelectorFromString("performWithWMBridgeDelegate")

    private static let cid: Int32 = mainConnection?() ?? 0

    static var bridgedMoveAvailable: Bool {
        guard let cls = objc_getClass(bridgedClassName) as? AnyClass else { return false }
        return class_respondsToSelector(cls, performSelector)
    }

    static var symbolStatus: [(name: String, found: Bool)] {
        [
            ("SLSMainConnectionID", mainConnection != nil),
            ("SLSCopyManagedDisplaySpaces", copyDisplaySpaces != nil),
            ("SLSCopySpacesForWindows", copySpacesForWindows != nil),
            ("SLSGetActiveSpace", activeSpaceFn != nil),
            ("\(bridgedClassName).performWithWMBridgeDelegate", bridgedMoveAvailable),
            ("CGSGetSymbolicHotKeyValue", hotKeyValue != nil),
            ("CGSIsSymbolicHotKeyEnabled", hotKeyEnabled != nil),
            ("CGSSetSymbolicHotKeyEnabled", setHotKeyEnabledFn != nil),
            ("_AXUIElementGetWindow", axWindowIDFn != nil),
            ("_AXUIElementCreateWithRemoteToken", axRemoteTokenFn != nil),
            ("CoreDockSendDragWindowMessage", dockDragFn != nil),
        ]
    }

    /// Raw output of SLSCopyManagedDisplaySpaces: one dictionary per display, with
    /// "Display Identifier" and "Spaces" (each with "ManagedSpaceID" and "type"; type 4 = full screen).
    static func managedDisplaySpaces() -> [[String: Any]] {
        guard let copy = copyDisplaySpaces, let raw = copy(cid) else { return [] }
        return Unmanaged<CFArray>.fromOpaque(raw).takeRetainedValue() as? [[String: Any]] ?? []
    }

    /// The visible Space on the display that has focus (0 if unknown).
    static func activeSpace() -> UInt64 { activeSpaceFn?(cid) ?? 0 }

    /// The Spaces a window is on (mask 0x7 = all). Empty for minimized/hidden windows.
    static func spaces(ofWindow id: UInt32) -> [UInt64] {
        guard let copy = copySpacesForWindows,
              let raw = copy(cid, 0x7, [NSNumber(value: id)] as CFArray) else { return [] }
        return (Unmanaged<CFArray>.fromOpaque(raw).takeRetainedValue() as? [NSNumber] ?? []).map(\.uint64Value)
    }

    /// Hands a move to SkyLight's window-management bridge (macOS 26.4+). Asynchronous and
    /// fire-and-forget: the caller must check `spaces(ofWindow:)` afterwards.
    static func bridgedMove(windowIDs: [UInt32], toSpace space: UInt64) {
        guard bridgedMoveAvailable,
              let cls = objc_getClass(bridgedClassName) as? AnyClass,
              let send = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend") else { return }
        let sendObject = unsafeBitCast(send, to: MsgSendObject.self)
        let sendInit = unsafeBitCast(send, to: MsgSendInitWindows.self)
        let sendVoid = unsafeBitCast(send, to: MsgSendVoid.self)
        let windows = windowIDs.map { NSNumber(value: $0) } as NSArray
        autoreleasepool {
            let classPointer = UnsafeRawPointer(Unmanaged.passUnretained(cls as AnyObject).toOpaque())
            guard let allocated = sendObject(classPointer, NSSelectorFromString("alloc")) else { return }
            let windowsPointer = UnsafeRawPointer(Unmanaged.passUnretained(windows).toOpaque())
            guard let operation = sendInit(allocated, NSSelectorFromString("initWithWindows:spaceID:"), windowsPointer, space)
            else { return }
            sendVoid(operation, performSelector)
            sendVoid(operation, NSSelectorFromString("release"))
        }
        withExtendedLifetime(windows) {}
    }

    /// "Switch to Desktop N" is symbolic hot key 118 + N - 1, for N in 1...16.
    static func desktopHotKey(number: Int) -> (symbolic: Int32, keyCode: UInt16, flags: UInt32)? {
        guard (1...16).contains(number), let get = hotKeyValue else { return nil }
        let symbolic = Int32(118 + number - 1)
        var character: UInt16 = 0, keyCode: UInt16 = 0
        var flags: UInt32 = 0
        guard get(symbolic, &character, &keyCode, &flags) == 0, keyCode != 0xFFFF, keyCode != 0 || flags != 0
        else { return nil }
        return (symbolic, keyCode, flags)
    }

    static var dockDragAvailable: Bool { dockDragFn != nil }

    /// Dock's window-drag state (HIServices): 1 = treat `window` as being dragged, so the next desktop
    /// switch carries it along; 2 = clear. Must always be cleared, or trackpad desktop swipes stop working.
    static func dockDragMessage(_ message: Int32, window: UInt32) { _ = dockDragFn?(message, window) }

    static func isHotKeyEnabled(_ symbolic: Int32) -> Bool { hotKeyEnabled?(symbolic) ?? false }

    static func setHotKeyEnabled(_ symbolic: Int32, _ enabled: Bool) { _ = setHotKeyEnabledFn?(symbolic, enabled) }

    static func axWindowID(_ element: AXUIElement) -> UInt32? {
        var id: UInt32 = 0
        guard axWindowIDFn?(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    /// An AX element of another process by its internal element ID. Finds windows on other desktops,
    /// which `kAXWindowsAttribute` leaves out. Same technique as AltTab. Read-only lookup.
    static func remoteTokenElement(pid: Int32, elementID: UInt64) -> AXUIElement? {
        guard let create = axRemoteTokenFn else { return nil }
        var token = Data(count: 20)
        token.withUnsafeMutableBytes { raw in
            raw.storeBytes(of: pid, toByteOffset: 0, as: Int32.self)
            raw.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
            raw.storeBytes(of: Int32(0x636f_636f), toByteOffset: 8, as: Int32.self)  // "coco"
            raw.storeBytes(of: elementID, toByteOffset: 12, as: UInt64.self)
        }
        return create(token as CFData)?.takeRetainedValue()
    }

    static var remoteTokenAvailable: Bool { axRemoteTokenFn != nil }
}
