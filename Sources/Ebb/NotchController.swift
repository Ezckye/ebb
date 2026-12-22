// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Observation
import SwiftUI

/// What the views need to know about the notch and whether the shell is open.
@MainActor @Observable
final class NotchState {
    var isOpen = false
    /// Whether the list of output devices is showing.
    var choosing = false
    var notch = CGSize(width: 190, height: 32)
    var hasNotch = true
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
        panel.orderFrontRegardless()
    }

    /// The screen with a notch, or else the one with the menu bar.
    private var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }

    private func screensChanged() {
        guard let screen else { return }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            state.hasNotch = true
            state.notch = CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            state.hasNotch = false
            state.notch = CGSize(width: 150, height: max(24, screen.frame.maxY - screen.visibleFrame.maxY))
        }
        updateStatusItem()
        layout()
        Log.note("screen \(Int(screen.frame.width))x\(Int(screen.frame.height)), notch \(state.hasNotch ? "\(Int(state.notch.width))x\(Int(state.notch.height))" : "none")")
    }

    /// Re-runs `layout` whenever something that affects the window's size changes.
    private func watch() {
        withObservationTracking {
            _ = (state.isOpen, state.choosing, mixer.outputs.devices.count, state.introduced, mixer.rows.count, mixer.access, mixer.ear != nil, mixer.showsEars)
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self?.layout()
                self?.watch()
            } }
        }
    }

    /// The window is only as large as what it shows, so it never blocks clicks meant
    /// for the menu bar. It grows at once and shrinks after the closing animation.
    private func layout() {
        guard let screen else { return }
        let size: CGSize
        if state.isOpen {
            size = CGSize(width: Metrics.openWidth + Metrics.flare * 2, height: Metrics.openHeight(state, mixer) + 24)
        } else {
            let ears = mixer.ear != nil && mixer.showsEars && state.hasNotch ? Metrics.ear * 2 : 0
            size = CGSize(width: state.notch.width + ears + Metrics.flare * 2, height: state.notch.height + 1)
        }
        let frame = NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        shrinking?.cancel()
        // Without a notch there is nothing at the top of the screen until sound steps back.
        panel.ignoresMouseEvents = !state.hasNotch && !state.isOpen
        if frame.width >= panel.frame.width, frame.height >= panel.frame.height {
            panel.setFrame(frame, display: true)
        } else {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.panel.setFrame(frame, display: true) } }
            shrinking = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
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
        let size = CGSize(width: Metrics.openWidth + Metrics.flare * 2, height: Metrics.openHeight(state, mixer) + 24)
        panel.setFrame(NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    private func toggle() { state.isOpen && state.introduced ? close() : open() }

    private func close() {
        closing?.cancel()
        state.isOpen = false
        state.choosing = false
    }

    private func hovered(_ inside: Bool) {
        closing?.cancel()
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

    // MARK: Menu bar item, only for displays without a notch

    private func updateStatusItem() {
        if state.hasNotch {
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

    private func showSettings() {
        close()
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 520), styleMask: [.titled, .closable], backing: .buffered, defer: false)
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
