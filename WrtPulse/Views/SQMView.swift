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

            Section("Basic Settings") {
                Toggle("Enable SQM Instance", isOn: $s.sqmConfig.enabled)
                Picker("Interface", selection: $s.sqmConfig.interface) {
                    ForEach(["wan", "pppoe-wan", "br-lan", "eth0"], id: \.self) { Text($0).tag($0) }
                }
                Stepper("Download: \(store.sqmConfig.downloadKbps) kbit/s", value: $s.sqmConfig.downloadKbps, in: 0...1000000, step: 500)
                Stepper("Upload: \(store.sqmConfig.uploadKbps) kbit/s", value: $s.sqmConfig.uploadKbps, in: 0...1000000, step: 500)
            }

            Section("Queue Discipline") {
                Picker("Queue Discipline", selection: $s.sqmConfig.qdisc) {
                    ForEach(["cake", "fq_codel", "codel", "pie"], id: \.self) { Text($0).tag($0) }
                }
                Picker("Queue Setup Script", selection: $s.sqmConfig.script) {
                    ForEach(["piece_of_cake.qos", "layer_cake.qos", "simple.qos", "simplest.qos"], id: \.self) { Text($0).tag($0) }
                }
                Picker("Ingress ECN", selection: $s.sqmConfig.ingressECN) {
                    Text("ECN").tag("ECN")
                    Text("NOECN").tag("NOECN")
                }
                Picker("Egress ECN", selection: $s.sqmConfig.egressECN) {
                    Text("NOECN").tag("NOECN")
                    Text("ECN").tag("ECN")
                }
                TextField("Ingress Opts", text: $s.sqmConfig.iqdiscOpts).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Egress Opts", text: $s.sqmConfig.eqdiscOpts).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Apply Recommended Per-Host Fairness (nat dual-host)") {
                    store.sqmConfig.qdisc = "cake"
                    store.sqmConfig.script = "piece_of_cake.qos"
                    store.sqmConfig.iqdiscOpts = "nat dual-dsthost"
                    store.sqmConfig.eqdiscOpts = "nat dual-srchost"
                }
                .font(.caption)
            }

            Section("Link Layer Adaptation") {
                Picker("Link Layer", selection: $s.sqmConfig.linklayer) {
                    Text("Ethernet (Fiber/Cable/VDSL)").tag("ethernet")
                    Text("ATM (ADSL)").tag("atm")
                    Text("None").tag("none")
                }
                Stepper("Per-Packet Overhead: \(store.sqmConfig.overhead) bytes", value: $s.sqmConfig.overhead, in: 0...64)
                HStack(spacing: 8) {
                    Button("44 (Fiber/Eth)") { store.sqmConfig.overhead = 44 }
                    Button("34 (PPPoE)") { store.sqmConfig.overhead = 34 }
                    Button("22 (VDSL)") { store.sqmConfig.overhead = 22 }
                }
                .buttonStyle(.bordered)
                .font(.caption2)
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
        .contentMargins(.bottom, 110, for: .scrollContent)
        .navigationTitle("SQM CAKE QoS")
        .toolbar { Button("Refresh") { Task { await store.loadSQM() } } }
        .task { await store.loadSQM() }
    }
}
