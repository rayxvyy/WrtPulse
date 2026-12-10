import SwiftUI
import Charts
import CoreImage.CIFilterBuiltins

struct DevicesView: View {
    @EnvironmentObject var store: RouterStore
    @State private var showWiFiEditor = false
    @State private var showScanner = false

    var body: some View {
        NavigationStack {
            List {
                // Live Per-Device Data Usage Chart
                Section("Live Device Usage (KB/s)") {
                    if store.devices.isEmpty {
                        Text("Waiting for device telemetry...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Chart(store.devices.prefix(6)) { dev in
                            BarMark(
                                x: .value("KB/s", dev.downloadKbps),
                                y: .value("Device", dev.name)
                            )
                            .foregroundStyle(.blue.gradient)
                        }
                        .frame(height: 165)
                    }
                }

                // Connected Devices List
                Section("Connected Devices (\(store.devices.count))") {
                    ForEach(store.devices) { dev in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(dev.name).font(.headline)
                                Text("\(dev.ip) • \(dev.mac)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(String(format: "↓ %.0f KB/s  ↑ %.0f KB/s  •  %.1f MB", dev.downloadKbps, dev.uploadKbps, dev.totalSessionMB))
                                    .font(.caption2)
                                    .foregroundStyle(.blue)
                            }
                            Spacer()
                            Button(dev.isBlocked ? "Unblock" : "Block") {
                                Task { await store.toggleBlockDevice(dev) }
                            }
                            .buttonStyle(.bordered)
                            .tint(dev.isBlocked ? .green : .red)
                        }
                    }
                }
            }
            .navigationTitle("Devices & Wi-Fi")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Scan") { showScanner = true }
                    Button("Wi-Fi") { showWiFiEditor = true }
                }
            }
            .sheet(isPresented: $showWiFiEditor) {
                WiFiEditorSheet()
            }
            .sheet(isPresented: $showScanner) {
                WiFiScannerSheet()
            }
        }
    }
}

struct WiFiEditorSheet: View {
    @EnvironmentObject var store: RouterStore
    @Environment(\.dismiss) var dismiss
    @State private var qrBand: WiFiConfig? = nil

    var body: some View {
        NavigationStack {
            Form {
                wifiSection(cfg: $store.wifi2G)
                wifiSection(cfg: $store.wifi5G)
            }
            .navigationTitle("Wi-Fi Settings")
            .toolbar { Button("Done") { dismiss() } }
            .sheet(item: Binding(
                get: { qrBand.map { WiFiQRWrapper(config: $0) } },
                set: { qrBand = $0?.config }
            )) { wrapper in
                WiFiQRView(config: wrapper.config)
            }
        }
    }

    private func wifiSection(cfg: Binding<WiFiConfig>) -> some View {
        Section(cfg.wrappedValue.bandLabel) {
            TextField("SSID", text: cfg.ssid)
            SecureField("Password", text: cfg.key)
            TextField("Channel", text: cfg.channel)
            TextField("HT Mode", text: cfg.htmode)
            Toggle("WMM (Required for N/AC)", isOn: cfg.wmm)
            Toggle("Disassoc Low ACK", isOn: cfg.disassocLowAck)
            HStack {
                Button("Save & Reload") {
                    Task { await store.saveWiFi(cfg.wrappedValue) }
                }
                .buttonStyle(.borderedProminent)
                Spacer()
                Button("Show QR") {
                    qrBand = cfg.wrappedValue
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

private struct WiFiQRWrapper: Identifiable {
    var id: String { config.radioSection }
    let config: WiFiConfig
}

struct WiFiQRView: View {
    let config: WiFiConfig
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text(config.ssid).font(.title2.bold())
                Text(config.bandLabel).font(.subheadline).foregroundStyle(.secondary)
                if let img = generateQRCode(ssid: config.ssid, password: config.key) {
                    Image(uiImage: img)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 240, height: 240)
                        .padding()
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                }
                Text("Scan with iPhone Camera to join Wi-Fi")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("Guest Wi-Fi QR")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func generateQRCode(ssid: String, password: String) -> UIImage? {
        let payload = "WIFI:T:WPA;S:\(ssid);P:\(password);;"
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

struct WiFiScannerSheet: View {
    @EnvironmentObject var store: RouterStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.isScanningWiFi {
                    ProgressView("Scanning nearby 2.4 GHz & 5 GHz channels...")
                } else if store.scanResults.isEmpty {
                    Text("Tap Rescan to inspect nearby Wi-Fi interference.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.scanResults) { entry in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(entry.ssid).font(.headline)
                                Text("\(entry.band) • Channel \(entry.channel)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(entry.signalDbm) dBm")
                                .font(.caption.bold())
                                .foregroundStyle(entry.signalDbm > -70 ? .red : .green)
                        }
                    }
                }
            }
            .navigationTitle("Channel Scanner")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Rescan") { Task { await store.scanWiFiChannels() } }
                        .disabled(store.isScanningWiFi)
                }
            }
            .task { await store.scanWiFiChannels() }
        }
    }
}
