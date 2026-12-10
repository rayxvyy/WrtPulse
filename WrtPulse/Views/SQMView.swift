import SwiftUI

struct SQMView: View {
    @Environment(RouterStore.self) private var store

    var body: some View {
        @Bindable var s = store
        Form {
            Section("Status") {
                HStack {
                    Circle().fill(store.sqmRunning ? .green : .gray).frame(width: 10, height: 10)
                    Text(store.sqmRunning ? "SQM CAKE Active on \(store.sqmConfig.interface)" : "SQM Disabled")
                        .font(.subheadline.bold())
                }
            }

            Section("Bandwidth & Queue Discipline") {
                Toggle("Enable SQM", isOn: $s.sqmConfig.enabled)
                TextField("Interface (e.g. wan)", text: $s.sqmConfig.interface).textInputAutocapitalization(.never)
                Stepper("Download: \(store.sqmConfig.downloadKbps) kbit/s", value: $s.sqmConfig.downloadKbps, in: 0...1000000, step: 500)
                Stepper("Upload: \(store.sqmConfig.uploadKbps) kbit/s", value: $s.sqmConfig.uploadKbps, in: 0...1000000, step: 500)
                TextField("Queue Discipline", text: $s.sqmConfig.qdisc).textInputAutocapitalization(.never)
                TextField("Queue Script", text: $s.sqmConfig.script).textInputAutocapitalization(.never)
            }

            Section("Link Layer & Per-Host Fairness") {
                TextField("Link Layer", text: $s.sqmConfig.linklayer).textInputAutocapitalization(.never)
                Stepper("Overhead: \(store.sqmConfig.overhead) bytes", value: $s.sqmConfig.overhead, in: 0...64)
                TextField("Ingress Opts", text: $s.sqmConfig.iqdiscOpts).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Egress Opts", text: $s.sqmConfig.eqdiscOpts).textInputAutocapitalization(.never).autocorrectionDisabled()
            }

            Section {
                Button { Task { await store.saveSQM() } } label: {
                    HStack { Spacer(); Text("Save & Restart SQM").bold(); Spacer() }
                }
                .buttonStyle(.borderedProminent)
            }

            Section("Broadband Speed Test") {
                if !store.speedTestResult.isEmpty {
                    Text(store.speedTestResult).font(.subheadline.bold()).foregroundStyle(.blue)
                }
                Button { Task { await store.runSpeedTest() } } label: {
                    HStack {
                        if store.isTestingSpeed { ProgressView().padding(.trailing, 6) }
                        Text(store.isTestingSpeed ? "Running Speed Test..." : "Run Speed Test Now")
                    }
                }
                .disabled(store.isTestingSpeed)
            }
        }
        .navigationTitle("SQM CAKE QoS")
        .toolbar { Button("Refresh") { Task { await store.loadSQM() } } }
    }
}
