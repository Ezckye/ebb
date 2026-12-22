// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var mixer: Mixer
    @State private var launches = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                slider("Quiet Level", "How low an app goes when it steps back", $mixer.quiet, 0...0.6, mixer.quiet.formatted(.percent.precision(.fractionLength(0))))
                slider("Come Back After", "Silence needed before apps return", $mixer.hold, 0.5...5, seconds(mixer.hold))
                slider("Ignore Sounds Shorter Than", "Keeps notification pings from quieting anything", $mixer.minimum, 0...2, seconds(mixer.minimum))
            }
            Section {
                Toggle(isOn: $mixer.inMenuBar) {
                    Text("Use the menu bar instead of the notch")
                    Text("Leaves the notch free for another app. If the icon does not fit in the menu bar, open Ebb from Applications to return here.")
                }
                Toggle("Show activity beside the notch", isOn: $mixer.showsEars)
                    .disabled(mixer.inMenuBar)
                Toggle("Open at login", isOn: $launches)
                    .onChange(of: launches) { _, on in setLaunch(on) }
                if let problem { Text(problem).foregroundStyle(.secondary) }
            }
            Section {
                LabeledContent("Sound stays on this Mac. Ebb saves only your ranking, volumes and settings.") {
                    Button("Quit Ebb") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
    }

    private func seconds(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) + " s" }

    private func slider(_ title: String, _ detail: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ text: String) -> some View {
        LabeledContent {
            HStack {
                Slider(value: value, in: range) { Text(title) }.labelsHidden().frame(width: 130)
                Text(text).monospacedDigit().frame(width: 44, alignment: .trailing)
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }

    private func setLaunch(_ on: Bool) {
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch {
            problem = "macOS did not allow that: \(error.localizedDescription)"
            launches = SMAppService.mainApp.status == .enabled
        }
    }
}
