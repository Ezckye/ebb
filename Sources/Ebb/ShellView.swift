// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// The notch's outline: flared where it meets the screen edge, rounded below.
/// Detached, it is the plain rounded panel that hangs from the menu bar icon.
struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat
    var detached = false
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(flare, radius) }
        set { (flare, radius) = (newValue.first, newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        if detached { return Path(roundedRect: r.insetBy(dx: flare, dy: 0), cornerRadius: radius, style: .continuous) }
        let k = min(radius, r.height / 2), left = r.minX + flare, right = r.maxX - flare
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: r.minY + flare), control: CGPoint(x: left, y: r.minY))
        p.addLine(to: CGPoint(x: left, y: r.maxY - k))
        p.addQuadCurve(to: CGPoint(x: left + k, y: r.maxY), control: CGPoint(x: left, y: r.maxY))
        p.addLine(to: CGPoint(x: right - k, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: right, y: r.maxY - k), control: CGPoint(x: right, y: r.maxY))
        p.addLine(to: CGPoint(x: right, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: right, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// A shell that grows out of the notch. It is black where it meets the hardware and
/// melts into Liquid Glass below. The shell is the only glass surface, so the
/// controls on it are plain, as Apple advises against stacking glass on glass.
struct ShellView: View {
    let mixer: Mixer
    let state: NotchState
    let hover: (Bool) -> Void
    let toggle: () -> Void
    let showSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var showsEar: Bool { mixer.ear != nil && mixer.showsEars && !state.inBar }
    private var size: CGSize {
        if state.isOpen || state.inBar { return CGSize(width: Metrics.openWidth, height: Metrics.openHeight(state, mixer)) }
        return CGSize(width: state.notch.width + (showsEar ? Metrics.ear * 2 : 0), height: state.notch.height)
    }

    var body: some View {
        let shape = NotchShape(flare: state.isOpen || state.inBar ? Metrics.flare : 5, radius: state.isOpen || state.inBar ? 28 : 11, detached: state.inBar)
        ZStack(alignment: .top) {
            if state.isOpen {
                content
                    .frame(width: Metrics.openWidth, height: Metrics.openHeight(state, mixer), alignment: .top)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            } else if let ear = mixer.ear, showsEar {
                EarView(mixer: mixer, ear: ear)
                    .padding(.horizontal, 14)
                    .frame(height: state.notch.height)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width + Metrics.flare * 2, height: size.height)
        .clipShape(shape)
        .background { shape.fill(melt) }
        .background {
            // Only while open: glass has a cost, and the closed notch is all black.
            if state.isOpen && !reduceTransparency {
                Color.clear.glassEffect(.regular, in: shape).transition(.opacity)
            }
        }
        .contentShape(shape)
        .opacity(state.isOpen || !state.inBar ? 1 : 0)
        .onHover(perform: hover)
        .onTapGesture { if !state.isOpen { toggle() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ebb")
        .accessibilityAction(named: Text(state.isOpen ? "Close mixer" : "Open mixer"), toggle)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.22), value: size)
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.22), value: state.isOpen)
        .animation(.easeOut(duration: 0.2), value: showsEar)
        .environment(\.colorScheme, .dark)
        .tint(.white)
    }

    /// Solid through the notch, then thinning. Enough stays at the foot to keep white
    /// text readable over a bright window. Closed, every stop is black, so it animates.
    private var melt: LinearGradient {
        let clear = state.isOpen && !reduceTransparency
        // There is no hardware to match below the menu bar, so the glass is even.
        if state.inBar { return LinearGradient(colors: [.black.opacity(clear ? 0.45 : 1), .black.opacity(clear ? 0.35 : 1)], startPoint: .top, endPoint: .bottom) }
        let edge = min(1, state.notch.height / max(size.height, 1))
        return LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: clear ? min(edge + 0.02, 1) : 0.1),
            .init(color: .black.opacity(clear ? 0.74 : 1), location: clear ? min(edge + 0.24, 1) : 0.4),
            .init(color: .black.opacity(clear ? 0.42 : 1), location: clear ? 0.72 : 0.7),
            .init(color: .black.opacity(clear ? 0.30 : 1), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: state.notch.height)
            if state.introduced {
                MixerView(mixer: mixer, state: state, showSettings: showSettings)
            } else {
                IntroView {
                    state.introduced = true
                    mixer.start()
                }
            }
        }
    }
}

/// Beside the notch: the app that is stepping back and how loud it still is, and the app it made way for.
private struct EarView: View {
    let mixer: Mixer
    let ear: (id: String, by: String, gain: Double)

    var body: some View {
        HStack {
            HStack(spacing: 7) {
                icon(ear.id)
                Capsule().fill(.white.opacity(0.28)).frame(width: 24, height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(4, 24 * ear.gain), height: 4) }
            }
            Spacer()
            icon(ear.by)
        }
        .animation(.linear(duration: 0.05), value: ear.gain)
        .accessibilityElement()
        .accessibilityLabel("\(mixer.name(ear.id)) is stepping back for \(mixer.name(ear.by))")
    }

    @ViewBuilder private func icon(_ id: String) -> some View {
        if let image = mixer.icon(id) { Image(nsImage: image).resizable().frame(width: 18, height: 18) }
    }
}

/// A flat button for use on the glass shell.
struct ShellButton: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? .black : .white)
            .padding(.horizontal, 14)
            .frame(minHeight: prominent ? 42 : 30)
            .background(.white.opacity(prominent ? (configuration.isPressed ? 0.8 : 1) : (configuration.isPressed ? 0.3 : 0.16)), in: Capsule())
            .contentShape(Capsule())
    }
}

private struct IntroView: View {
    let done: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("To turn your apps down, Ebb has to hear them")
                .font(.system(size: 24, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("macOS will ask for System Audio Recording. Ebb never uses your microphone. Sound is adjusted as it plays, and nothing is saved or sent.")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: done) { Text("Continue").font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity) }
                .buttonStyle(ShellButton(prominent: true))
        }
        .padding(.horizontal, 30)
        .padding(.top, 20)
    }
}
