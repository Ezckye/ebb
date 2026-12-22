// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Observation
import SwiftUI

/// What the views need to know about where the shell is and whether the shell is open.
@MainActor @Observable
final class NotchState {
    var isOpen = false
    /// Whether the list of output devices is showing.
    var choosing = false
    var notch = CGSize(width: 190, height: 32)
    /// Whether Ebb opens from a menu bar icon, by choice or because the display has no notch.
    var inBar = false
    var introduced = UserDefaults.standard.bool(forKey: "introduced") {
        didSet { UserDefaults.standard.set(introduced, forKey: "introduced") }
    }
}

enum Metrics {
    static let ear: CGFloat = 70
    static let flare: CGFloat = 8
    static let openWidth: CGFloat = 408
    static let row: CGFloat = 60
    static let maxRows = 6
    static let device: CGFloat = 40
    static let maxDevices = 5

    @MainActor static func openHeight(_ state: NotchState, _ mixer: Mixer) -> CGFloat {
        if !state.introduced { return state.notch.height + 282 }
        let notice: CGFloat = mixer.access == .unheard ? 92 : 0
        let rows = CGFloat(min(max(mixer.rows.count, 1), maxRows))
        return state.notch.height + 54 + notice + rows * row + 52 + devicesHeight(state, mixer)
    }

    @MainActor static func devicesHeight(_ state: NotchState, _ mixer: Mixer) -> CGFloat {
        state.choosing ? CGFloat(min(max(mixer.outputs.devices.count, 1), maxDevices)) * device + 14 : 0
    }
}

private final class ShellPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    // AppKit would push the window below the menu bar.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// Lets the first click act on a control instead of only focusing the panel.
private final class ShellHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchController: NSObject {
    private let mixer: Mixer
    private let state = NotchState()
    private let panel: ShellPanel
    private var status: NSStatusItem?
    private var outside: Any?
    private var settings: NSWindow?
    private var closing: DispatchWorkItem?
    private var shrinking: DispatchWorkItem?

    init(mixer: Mixer) {
        self.mixer = mixer
        panel = ShellPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let host = ShellHost(rootView: ShellView(mixer: mixer, state: state, hover: { [weak self] in self?.hovered($0) },
                                                 toggle: { [weak self] in self?.toggle() }, showSettings: { [weak self] in self?.showSettings() }))
        host.sizingOptions = []
        panel.contentView = host
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        screensChanged()
        watch()
    }

    /// The screen with a notch, or else the one with the menu bar.
    private var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }

    private var hasNotch: Bool { (screen?.safeAreaInsets.top ?? 0) > 0 && screen?.auxiliaryTopLeftArea != nil && screen?.auxiliaryTopRightArea != nil }
    private var wantsBar: Bool { mixer.inMenuBar || !hasNotch }

    private func screensChanged() {
        guard let screen else { return }
        let moved = state.inBar != wantsBar
        if moved { close() }
        state.inBar = wantsBar
        if state.inBar {
            state.notch = CGSize(width: Metrics.openWidth, height: 8)
        } else if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            state.notch = CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        }
        updateStatusItem()
        if moved, !state.inBar { panel.setFrame(frame(on: screen), display: true) }
        layout()
        Log.note("screen \(Int(screen.frame.width))x\(Int(screen.frame.height)), \(state.inBar ? "in the menu bar" : "notch \(Int(state.notch.width))x\(Int(state.notch.height))")")
    }

    /// Re-runs `layout` whenever something that affects the window's size changes.
    private func watch() {
        withObservationTracking {
            _ = (state.isOpen, state.choosing, mixer.outputs.devices.count, state.introduced, mixer.rows.count, mixer.access, mixer.ear != nil, mixer.showsEars, mixer.inMenuBar)
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self else { return }
                if self.state.inBar != self.wantsBar { self.screensChanged() } else { self.layout() }
                self.watch()
            } }
        }
    }

    /// The window is only as large as what it shows, so it never blocks clicks meant
    /// for the menu bar. It grows at once and shrinks after the closing animation.
    private func layout() {
        guard let screen else { return }
        shrinking?.cancel()
        panel.ignoresMouseEvents = state.inBar && !state.isOpen
        if state.inBar && !state.isOpen {
            shrink { $0.orderOut(nil) }
            return
        }
        let frame = self.frame(on: screen)
        if frame.width >= panel.frame.width, frame.height >= panel.frame.height {
            panel.setFrame(frame, display: true)
        } else {
            shrink { $0.setFrame(frame, display: true) }
        }
        panel.orderFrontRegardless()
    }

    private func shrink(_ change: @escaping @MainActor (NSPanel) -> Void) {
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { if let self { change(self.panel) } } }
        shrinking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func frame(on screen: NSScreen, opening: Bool = false) -> NSRect {
        var size = CGSize(width: Metrics.openWidth + Metrics.flare * 2, height: Metrics.openHeight(state, mixer) + 24)
        if state.inBar {
            // Under the icon, on whichever display it was clicked, and never past the screen's edge.
            let icon = status?.button?.window
            let bar = icon?.screen ?? screen
            let top = bar.frame.maxY - max(NSStatusBar.system.thickness, bar.safeAreaInsets.top) - 6
            let middle = (icon?.frame.midX ?? bar.frame.maxX) - size.width / 2
            return NSRect(x: min(max(middle, bar.frame.minX), bar.frame.maxX - size.width).rounded(), y: top - size.height, width: size.width, height: size.height)
        }
        if !state.isOpen && !opening {
            let ears = mixer.ear != nil && mixer.showsEars ? Metrics.ear * 2 : 0
            size = CGSize(width: state.notch.width + ears + Metrics.flare * 2, height: state.notch.height + 1)
        }
        return NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height, width: size.width, height: size.height)
    }

    // MARK: Opening

    func open() {
        closing?.cancel()
        layoutForOpening()
        state.isOpen = true
    }

    /// Grow the window before the shape starts to move, or its first frames are cut off.
    private func layoutForOpening() {
        guard !state.isOpen, let screen else { return }
        shrinking?.cancel()
        panel.setFrame(frame(on: screen, opening: true), display: true)
        guard state.inBar else { return }
        panel.orderFrontRegardless()
        // Only sees clicks in other apps. A click on the icon is left to the icon.
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state.introduced else { return }
                if let icon = self.status?.button?.window?.frame, icon.contains(NSEvent.mouseLocation) { return }
                self.close()
            }
        }
    }

    private func toggle() { state.isOpen && state.introduced ? close() : open() }

    private func close() {
        closing?.cancel()
        state.isOpen = false
        state.choosing = false
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
    }

    private func hovered(_ inside: Bool) {
        closing?.cancel()
        // From the menu bar, a click opens and closes the mixer, as it does for a menu.
        guard !state.inBar else { return }
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated {
            guard let self else { return }
            if inside { self.open(); return }
            // The introduction stays until it is answered, and a drag may leave the shell.
            guard self.state.introduced else { return }
            if NSEvent.pressedMouseButtons != 0 { self.hovered(false) } else { self.close() }
        } }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.12 : 0.35), execute: work)
    }

    // MARK: Menu bar item

    private func updateStatusItem() {
        if !state.inBar {
            if let status { NSStatusBar.system.removeStatusItem(status) }
            status = nil
        } else if status == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "water.waves", accessibilityDescription: "Ebb")
            item.button?.target = self
            item.button?.action = #selector(statusClicked)
            status = item
        }
    }

    @objc private func statusClicked() { toggle() }

    // MARK: Settings

    func showSettings() {
        close()
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 600), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Ebb Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(mixer: mixer))
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }
}
