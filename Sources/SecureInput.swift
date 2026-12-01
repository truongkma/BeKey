import Cocoa
import Carbon

/// A focused password field turns on secure input, and macOS then forces ABC on every app and gives no key
/// to any input method, event tap or HID listener until the app holding it turns it off.
/// - Closing the field's tab or window (or a login page moving on) leaves BeKey off: select it again once
///   secure input is off.
/// - Chrome keeps secure input while it is in the background with a password field focused (measured; Safari
///   does not), so switching apps leaves the whole Mac on ABC. Nothing outside Chrome can end that cleanly
///   (measured), so say so in a small toast: going back and clicking a text field ends it.
enum SecureInput {
    private static var wasSelected = false, pushedOut = false
    /// BeKey is the user's choice. Secure input makes even BeKey see ABC as selected, so only learn it while
    /// off; started while on: BeKey is running, so it is in use.
    private static var chosen = true
    private static var timer: Timer?
    private static var backgroundTicks = 0

    static func watch() {
        wasSelected = beKeySelected()
        if !IsSecureEventInputEnabled() { chosen = wasSelected }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDistributedCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { SecureInput.sourceChanged() }
        }, kTISNotifySelectedKeyboardInputSourceChanged, nil, .deliverImmediately)
        // Switching apps posts no input-source change when ABC is already shown: check from here too.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { _ in startChecking() }
        startChecking()   // BeKey (re)started while a password field already holds secure input
    }

    /// Entering a password field posts this notification too.
    private static func sourceChanged() {
        let selected = beKeySelected()
        if wasSelected, !selected, IsSecureEventInputEnabled() { pushedOut = true }
        // shortcut: a deliberate switch to ABC while secure input is on is undone too; rare, ignore until reported.
        if selected { pushedOut = false }
        if !IsSecureEventInputEnabled() { chosen = selected }
        wasSelected = selected
        startChecking()
    }

    /// No notification says secure input ended or its app went to the background: check twice a second,
    /// only while secure input is on.
    private static func startChecking() {
        guard IsSecureEventInputEnabled() || pushedOut, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { t in
            if IsSecureEventInputEnabled() {
                let holder = holderPID()
                // Two checks in a row (~1 s): a quick switch away and back shows nothing.
                backgroundTicks = chosen && blocksOthers(holder: holder, front: NSWorkspace.shared.frontmostApplication?.processIdentifier)
                    ? backgroundTicks + 1 : 0
                if backgroundTicks >= 2, let holder, let name = NSRunningApplication(processIdentifier: holder)?.localizedName {
                    Toast.show("🔒 Click vào một ô nhập trong \(name) để gõ tiếng Việt")
                } else if backgroundTicks == 0 {
                    Toast.hide()
                }
                return
            }
            t.invalidate(); timer = nil; backgroundTicks = 0
            Toast.hide()
            if pushedOut, !beKeySelected(), let me = beKey() { TISSelectInputSource(me) }
            pushedOut = false
        }
    }

    /// The lock hits the app the user is in only when another app holds it: in the holder itself the user is
    /// at (or near) its password field, where ABC is expected.
    static func blocksOthers(holder: pid_t?, front: pid_t?) -> Bool {
        guard let holder else { return false }
        return holder != front
    }

    /// The process holding secure input. From the IORegistry: CGSessionCopyCurrentDictionary named the wrong
    /// app (measured).
    private static func holderPID() -> pid_t? {
        guard let users = IORegistryEntryCreateCFProperty(IORegistryGetRootEntry(kIOMainPortDefault),
                                                          "IOConsoleUsers" as CFString, nil, 0)?
            .takeRetainedValue() as? [[String: Any]] else { return nil }
        return users.lazy.compactMap { $0["kCGSSessionSecureInputPID"] as? pid_t }.first
    }

    private static func beKey() -> TISInputSource? {
        let filter = [kTISPropertyInputSourceID as String: Bundle.main.bundleIdentifier ?? ""] as CFDictionary
        return (TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource])?.first
    }

    private static func beKeySelected() -> Bool {
        let current = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        guard let id = TISGetInputSourceProperty(current, kTISPropertyInputSourceID) else { return false }
        return Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String == Bundle.main.bundleIdentifier
    }
}

/// A small pill under the menu bar: never takes focus or clicks, on every Space, gone when the lock ends.
enum Toast {
    private static var panel: NSPanel?

    static func show(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 28, height: 28)
        let p = panel ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        let box = NSView(frame: NSRect(origin: .zero, size: size))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
        box.layer?.cornerRadius = size.height / 2
        label.frame.origin = NSPoint(x: 14, y: (size.height - label.frame.height) / 2)
        box.addSubview(label)
        p.contentView = box
        if let screen = NSScreen.main?.visibleFrame {
            p.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 8, width: size.width, height: size.height), display: true)
        }
        p.orderFrontRegardless()
        panel = p
    }

    static func hide() { panel?.orderOut(nil) }
}
