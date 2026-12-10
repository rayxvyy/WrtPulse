import SwiftUI

struct SQMView: View {
    @EnvironmentObject var store: RouterStore

    var body: some View {
        NavigationStack {
            Form {
                Section("Status") {
                    HStack {
                        Circle().fill(store.sqmRunning ? .green : .gray).frame(width: 10, height: 10)
                        Text(store.sqmRunning ? "SQM CAKE Active on \(store.sqmConfig.interface)" : "SQM Disabled")
                            .font(.subheadline.bold())
                    }
                }

                Section("Bandwidth & Queue Discipline") {
                    Toggle("Enable SQM", isOn: $store.sqmConfig.enabled)
                    TextField("Interface (e.g. wan)", text: $store.sqmConfig.interface)
                        .textInputAutocapitalization(.never)
                    Stepper("Download: \(store.sqmConfig.downloadKbps) kbit/s", value: $store.sqmConfig.downloadKbps, in: 0...1000000, step: 500)
                    Stepper("Upload: \(store.sqmConfig.uploadKbps) kbit/s", value: $store.sqmConfig.uploadKbps, in: 0...1000000, step: 500)
                    TextField("Queue Discipline", text: $store.sqmConfig.qdisc)
                        .textInputAutocapitalization(.never)
                    TextField("Queue Setup Script", text: $store.sqmConfig.script)
                        .textInputAutocapitalization(.never)
                }

                Section("Link Layer & Per-Host Fairness") {
                    TextField("Link Layer", text: $store.sqmConfig.linklayer)
                        .textInputAutocapitalization(.never)
                    Stepper("Overhead: \(store.sqmConfig.overhead) bytes", value: $store.sqmConfig.overhead, in: 0...64)
                    TextField("Ingress Opts (e.g. nat dual-dsthost)", text: $store.sqmConfig.iqdiscOpts)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Egress Opts (e.g. nat dual-srchost)", text: $store.sqmConfig.eqdiscOpts)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    Button {
                        Task { await store.saveSQM() }
                    } label: {
                        HStack {
                            Spacer()
                            Text("Save & Restart SQM").bold()
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }

                Section("Live Speed Test (Through Router)") {
                    if !store.speedTestResult.isEmpty {
                        Text(store.speedTestResult)
                            .font(.subheadline.bold())
                            .foregroundStyle(.blue)
                    }
                    Button {
                        Task { await store.runSpeedTest() }
                    } label: {
                        HStack {
                            if store.isTestingSpeed { ProgressView().padding(.trailing, 6) }
                            Text(store.isTestingSpeed ? "Running Speed Test..." : "Run Speed Test Now")
                        }
                    }
                    .disabled(store.isTestingSpeed)
                }
            }
            .navigationTitle("SQM CAKE")
            .toolbar {
                Button("Refresh") { Task { await store.loadSQM() } }
            }
        }
    }
}
