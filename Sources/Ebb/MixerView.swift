// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

struct MixerView: View {
    @Bindable var mixer: Mixer
    let state: NotchState
    let showSettings: () -> Void
    @State private var drag: (id: String, start: Int, offset: CGFloat)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(mixer.headline)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("Automatic mixing", isOn: $mixer.auto)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(.blue)
                    .help("Let higher apps quiet the ones below")
            }
            .padding(.horizontal, 24)
            .frame(height: 54)

            if mixer.access == .unheard { notice }

            if mixer.rows.isEmpty {
                Text("Apps appear here when they make a sound. Higher ones quiet the ones below.")
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .frame(height: Metrics.row)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(mixer.rows.enumerated()), id: \.element.id) { index, row in
                            AppRow(mixer: mixer, row: row, lifted: drag?.id == row.id, handle: reorder(row.id, index))
                                .offset(y: offset(row.id, index))
                                .zIndex(drag?.id == row.id ? 1 : 0)
                                .accessibilityAction(named: "Move up") { mixer.move(row.id, to: index - 1) }
                                .accessibilityAction(named: "Move down") { mixer.move(row.id, to: index + 1) }
                        }
                    }
                    .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15), value: mixer.rows.map(\.id))
                }
                .scrollDisabled(mixer.rows.count <= Metrics.maxRows || drag != nil)
                .scrollIndicators(.never)
                .frame(height: CGFloat(min(mixer.rows.count, Metrics.maxRows)) * Metrics.row)
            }

            OutputBar(outputs: mixer.outputs, state: state, showSettings: showSettings)
            if state.choosing { DeviceList(outputs: mixer.outputs, state: state).frame(height: Metrics.devicesHeight(state, mixer), alignment: .top) }
        }
    }

    private var notice: some View {
        HStack(spacing: 12) {
            Text("Ebb can’t hear this yet. If sound is playing, allow Ebb under Screen & System Audio Recording.")
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(ShellButton())
        }
        .padding(.horizontal, 24)
        .frame(height: 92, alignment: .top)
    }

    private func offset(_ id: String, _ index: Int) -> CGFloat {
        guard let drag, drag.id == id else { return 0 }
        return CGFloat(drag.start - index) * Metrics.row + drag.offset
    }

    private func reorder(_ id: String, _ index: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                if drag == nil { drag = (id, index, 0) }
                guard let start = drag?.start else { return }
                let limit = CGFloat(mixer.rows.count - 1) * Metrics.row
                let position = min(max(CGFloat(start) * Metrics.row + value.translation.height, 0), limit)
                drag?.offset = position - CGFloat(start) * Metrics.row
                let target = Int((position / Metrics.row).rounded())
                if let current = mixer.rows.firstIndex(where: { $0.id == id }), current != target { mixer.move(id, to: target) }
            }
            .onEnded { _ in withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15)) { drag = nil } }
    }
}

private struct AppRow<Handle: Gesture>: View {
    let mixer: Mixer
    let row: Mixer.Row
    let lifted: Bool
    let handle: Handle

    private var volume: Binding<Double> {
        Binding { mixer.volumes[row.id] ?? 1 } set: { mixer.setVolume(row.id, $0) }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
                .frame(width: 30, height: 54)
                .contentShape(Rectangle())
                .gesture(handle)
                .accessibilityHidden(true)
            Image(nsImage: row.icon).resizable().frame(width: 34, height: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(mixer.status(row)).font(.system(size: 12)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Slider(value: volume, in: 0...1) { Text("\(row.name) volume") }
                .labelsHidden()
                .frame(width: 112)
                .disabled(mixer.excluded.contains(row.id))
        }
        .padding(.trailing, 14)
        .frame(height: 54)
        .background(alignment: .leading) { LevelFill(mixer: mixer, id: row.id) }
        .background(.white.opacity(lifted ? 0.26 : 0.10))
        .clipShape(shape)
        .shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: 14, y: 6)
        .animation(.easeOut(duration: 0.15), value: lifted)
        .padding(.horizontal, 14)
        .frame(height: Metrics.row)
        .contextMenu {
            Button(mixer.excluded.contains(row.id) ? "Let Ebb adjust \(row.name)" : "Leave \(row.name) alone") {
                mixer.setExcluded(row.id, !mixer.excluded.contains(row.id))
            }
        }
    }
}

/// On its own so that the 20 updates a second redraw only this.
private struct LevelFill: View {
    let mixer: Mixer
    let id: String
    var body: some View {
        GeometryReader { space in
            Rectangle().fill(.white.opacity(0.14))
                .frame(width: space.size.width * (mixer.levels[id] ?? 0))
                .animation(.linear(duration: 0.06), value: mixer.levels[id] ?? 0)
        }
        .accessibilityHidden(true)
    }
}

/// The device in use, its volume, and the way into the list of devices.
private struct OutputBar: View {
    let outputs: Outputs
    let state: NotchState
    let showSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button { state.choosing.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: outputs.current?.symbol ?? "speaker.slash").font(.system(size: 14)).frame(width: 22)
                    Text(outputs.current?.name ?? "No output").font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .rotationEffect(.degrees(state.choosing ? 180 : 0))
                        .animation(.easeOut(duration: 0.2), value: state.choosing)
                }
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Output: \(outputs.current?.name ?? "none")")
            .accessibilityHint("Shows the devices you can switch to")

            if let volume = outputs.volume {
                Button { outputs.setMuted(!outputs.muted) } label: {
                    Image(systemName: outputs.muted ? "speaker.slash.fill" : "speaker.fill").font(.system(size: 12))
                        .frame(width: 20, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!outputs.canMute)
                .accessibilityLabel(outputs.muted ? "Unmute" : "Mute")
                Slider(value: Binding { outputs.muted ? 0 : volume } set: { outputs.setVolume($0) }, in: 0...1) { Text("Output volume") }
                    .labelsHidden()
                    .frame(width: 100)
            } else if outputs.current != nil {
                Text("Volume is set on the device").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(2).frame(width: 100)
            }

            Button(action: showSettings) {
                Image(systemName: "gearshape").font(.system(size: 14, weight: .medium))
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.16), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .help("Settings")
        }
        .padding(.horizontal, 22)
        .frame(height: 52)
    }
}

private struct DeviceList: View {
    let outputs: Outputs
    let state: NotchState

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(outputs.devices) { device in
                    let chosen = device.id == outputs.current?.id
                    Button {
                        outputs.select(device)
                        state.choosing = false
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: device.symbol).font(.system(size: 14)).frame(width: 22)
                            Text(device.name).font(.system(size: 13, weight: chosen ? .semibold : .regular)).lineLimit(1)
                            Spacer()
                            if chosen { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: Metrics.device - 4)
                        .background(.white.opacity(chosen ? 0.20 : 0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .frame(height: Metrics.device)
                }
            }
        }
        .scrollIndicators(.never)
        .scrollDisabled(outputs.devices.count <= Metrics.maxDevices)
        .padding(.horizontal, 14)
        .transition(.opacity)
    }
}
