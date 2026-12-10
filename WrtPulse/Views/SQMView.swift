import SwiftUI

struct SQMView: View {
    @EnvironmentObject var store: RouterStore

    var body: some View {
        NavigationStack {
            Form {
                Section("SQM CAKE QoS") {
                    Toggle("Enable SQM", isOn: $store.sqmConfig.enabled)
                    Stepper("Download: \(store.sqmConfig.downloadKbps) kbit/s", value: $store.sqmConfig.downloadKbps, in: 1000...500000, step: 500)
                    Stepper("Upload: \(store.sqmConfig.uploadKbps) kbit/s", value: $store.sqmConfig.uploadKbps, in: 1000...500000, step: 500)
                    Stepper("Overhead: \(store.sqmConfig.overhead) bytes", value: $store.sqmConfig.overhead, in: 0...64)
                    TextField("Ingress Opts", text: $store.sqmConfig.iqdiscOpts)
                        .textInputAutocapitalization(.never)
                    TextField("Egress Opts", text: $store.sqmConfig.eqdiscOpts)
                        .textInputAutocapitalization(.never)
                    Button("Save & Restart SQM") {
                        Task { await store.saveSQM() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                Section("Router Speed Test (Cloudflare)") {
                    if !store.speedTestResult.isEmpty {
                        Text(store.speedTestResult).font(.headline)
                    }
                    Button(store.isTestingSpeed ? "Running Speed Test..." : "Run Speed Test") {
                        Task { await store.runSpeedTest() }
                    }
                    .disabled(store.isTestingSpeed)
                }

                Section("Live CAKE Qdisc Telemetry") {
                    Text(store.sqmStats.rawOutput.isEmpty ? "Tap Refresh to load tc -s qdisc output." : store.sqmStats.rawOutput)
                        .font(.system(.caption2, design: .monospaced))
                }
            }
            .navigationTitle("SQM CAKE")
            .toolbar {
                Button("Refresh") { Task { await store.loadSQM() } }
            }
        }
    }
}
