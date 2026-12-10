import SwiftUI
import Charts
import CoreImage.CIFilterBuiltins
import UIKit

struct DevicesView: View {
    @Environment(RouterStore.self) private var store
    @State private var sortMode = 0 // 0: Default, 1: Speed, 2: Connections
    @State private var filterMode = 0 // 0: Online, 1: Offline, 2: All
    @State private var searchText = ""
    @State private var selectedDevice: ClientDevice? = nil
    @State private var showWiFiEditor = false
    @State private var showScanner = false

    private var filteredDevices: [ClientDevice] {
        var list = store.devices
        if filterMode == 0 { list = list.filter(\.isOnline) }
        else if filterMode == 1 { list = list.filter { !$0.isOnline } }

        if !searchText.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(searchText) ||
                $0.ip.localizedCaseInsensitiveContains(searchText) ||
                $0.mac.localizedCaseInsensitiveContains(searchText) ||
                $0.vendor.localizedCaseInsensitiveContains(searchText)
            }
        }
        if sortMode == 1 {
            list.sort { ($0.downloadKbps + $0.uploadKbps) > ($1.downloadKbps + $1.uploadKbps) }
        } else if sortMode == 2 {
            list.sort { $0.connections > $1.connections }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // Sort Segmented Control (Default | Speed | Connections)
                    Picker("Sort", selection: $sortMode) {
                        Text("Default").tag(0)
                        Text("Speed").tag(1)
                        Text("Connections").tag(2)
                    }
                    .pickerStyle(.segmented)

                    // Filter Pills (Online | Offline | All)
                    let onlineCount = store.devices.filter(\.isOnline).count
                    let offlineCount = store.devices.count - onlineCount
                    HStack(spacing: 8) {
                        filterPill("Online \(onlineCount)", dot: .green, active: filterMode == 0) { filterMode = 0 }
                        filterPill("Offline \(offlineCount)", dot: .gray, active: filterMode == 1) { filterMode = 1 }
                        filterPill("All \(store.devices.count)", dot: nil, active: filterMode == 2) { filterMode = 2 }
                        Spacer()
                    }

                    // Device Cards
                    LazyVStack(spacing: 10) {
                        ForEach(filteredDevices) { dev in
                            Button {
                                selectedDevice = dev
                            } label: {
                                deviceRow(dev)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 124)
            }
            .navigationTitle("Connected Devices")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search name, IP, MAC, vendor...")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showScanner = true } label: { Image(systemName: "dot.radiowaves.left.and.right") }
                    Button { showWiFiEditor = true } label: { Image(systemName: "wifi") }
                }
            }
            .sheet(item: $selectedDevice) { dev in
                DeviceDetailSheet(device: dev)
            }
            .sheet(isPresented: $showWiFiEditor) { WiFiEditorSheet() }
            .sheet(isPresented: $showScanner) { WiFiScannerSheet() }
        }
    }

    private func filterPill(_ title: String, dot: Color?, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                Text(title).font(.caption.bold())
            }
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(active ? Color.blue : Color.white.opacity(0.08), in: Capsule())
            .foregroundStyle(active ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func deviceRow(_ dev: ClientDevice) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill((dev.isBlocked ? Color.red : Color.blue).opacity(0.16))
                    .frame(width: 42, height: 42)
                Image(systemName: iconForDevice(dev))
                    .font(.system(size: 18))
                    .foregroundStyle(dev.isBlocked ? .red : .blue)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(dev.name).font(.subheadline.bold()).lineLimit(1)
                    if dev.isBlocked {
                        Text("Blocked")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(.red.opacity(0.22), in: Capsule())
                            .foregroundStyle(.red)
                    } else if dev.isStaticIP {
                        Text("Static")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(.purple.opacity(0.22), in: Capsule())
                            .foregroundStyle(.purple)
                    }
                }
                HStack(spacing: 6) {
                    Text(dev.ip).font(.caption).foregroundStyle(.secondary)
                    Text(dev.vendor)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background((dev.vendor == "Private MAC" ? Color.orange : Color.blue).opacity(0.18), in: Capsule())
                        .foregroundStyle(dev.vendor == "Private MAC" ? .orange : .blue)
                }
                Text(dev.mac).font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                Text("\(dev.ssid) • \(dev.connections) conns • \(String(format: "%.1f MB", dev.totalMB))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                if dev.downloadKbps > 1 || dev.uploadKbps > 1 {
                    Text(formatKbps(dev.downloadKbps, arrow: "↓"))
                        .font(.caption.bold()).foregroundStyle(.cyan)
                    Text(formatKbps(dev.uploadKbps, arrow: "↑"))
                        .font(.caption2).foregroundStyle(.green)
                } else {
                    Text("Idle").font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    Circle().fill(dev.isOnline ? .green : .gray).frame(width: 6, height: 6)
                    Text(dev.isOnline ? "Online" : "Offline")
                        .font(.caption2.bold())
                        .foregroundStyle(dev.isOnline ? .green : .secondary)
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func iconForDevice(_ dev: ClientDevice) -> String {
        let n = dev.name.lowercased()
        if n.contains("iphone") { return "iphone" }
        if n.contains("ipad") { return "ipad" }
        if n.contains("desktop") || n.contains("pc") || n.contains("mac") { return "desktopcomputer" }
        if n.contains("tv") { return "appletv" }
        return "smartphone"
    }

    private func formatKbps(_ kbps: Double, arrow: String) -> String {
        if kbps >= 1000 { return String(format: "\(arrow)%.1f Mbps", kbps / 1000.0) }
        return String(format: "\(arrow)%.0f Kbps", kbps)
    }
}

// MARK: - Full Device Detail Sheet (WrtHub PRO Actions Included!)

struct DeviceDetailSheet: View {
    @Environment(RouterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let device: ClientDevice

    @State private var showRename = false
    @State private var newName = ""
    @State private var showPinIP = false
    @State private var newIP = ""
    @State private var showTimeControl = false
    @State private var startTime = "23:00:00"
    @State private var stopTime = "07:00:00"
    @State private var showBlockSite = false
    @State private var siteDomain = ""
    @State private var showPortFwd = false
    @State private var fwdPort = ""

    private var liveDevice: ClientDevice {
        store.devices.first(where: { $0.id == device.id }) ?? device
    }

    var body: some View {
        NavigationStack {
            List {
                // Device Info Card
                Section("Device Information") {
                    LabeledContent("IP Address", value: liveDevice.ip)
                    LabeledContent("MAC Address", value: liveDevice.mac)
                    LabeledContent("Vendor", value: liveDevice.vendor)
                    LabeledContent("Band / SSID", value: "\(liveDevice.band) • \(liveDevice.ssid)")
                    if let sig = liveDevice.signalDbm {
                        LabeledContent("Wi-Fi Signal", value: "\(sig) dBm")
                    }
                    if let rate = liveDevice.bitrateMbps, rate > 0 {
                        LabeledContent("Link Rate", value: String(format: "%.0f Mbps", rate))
                    }
                    LabeledContent("Active Connections", value: "\(liveDevice.connections)")
                    LabeledContent("Total Session Data", value: String(format: "%.1f MB", liveDevice.totalMB))
                }

                // Live Speed History Graph (PRO Feature!)
                let hist = store.deviceSpeedHistory[liveDevice.mac.lowercased()] ?? []
                if !hist.isEmpty {
                    Section("Live Speed History (Kbps)") {
                        Chart(hist) { pt in
                            AreaMark(x: .value("Time", pt.timestamp), y: .value("Down", pt.downloadKbps))
                                .foregroundStyle(.cyan.opacity(0.2))
                            LineMark(x: .value("Time", pt.timestamp), y: .value("Down", pt.downloadKbps))
                                .foregroundStyle(.cyan)
                            LineMark(x: .value("Time", pt.timestamp), y: .value("Up", pt.uploadKbps))
                                .foregroundStyle(.green)
                        }
                        .frame(height: 130)
                        .drawingGroup()
                    }
                }

                // Full Controls
                Section("Controls & Management") {
                    Button { newName = liveDevice.name; showRename = true } label: {
                        Label("Rename Device", systemImage: "pencil")
                    }
                    Button { newIP = liveDevice.ip; showPinIP = true } label: {
                        Label("Pin Static IP", systemImage: "pin.fill")
                    }
                    Button { showTimeControl = true } label: {
                        Label("Time Control (Curfew)", systemImage: "clock.badge.exclamationmark")
                    }
                    Button { showBlockSite = true } label: {
                        Label("Access Control (Block Site)", systemImage: "hand.raised.fill")
                    }
                    Button { showPortFwd = true } label: {
                        Label("Port Forwarding", systemImage: "arrow.triangle.branch")
                    }
                    if !liveDevice.ifname.isEmpty {
                        Button {
                            Task { await store.kickWiFiClient(liveDevice) }
                        } label: {
                            Label("Kick / Reconnect Wi-Fi", systemImage: "wifi.exclamationmark")
                        }
                    }
                    Button {
                        UIPasteboard.general.string = "\(liveDevice.name) | \(liveDevice.ip) | \(liveDevice.mac)"
                        store.showBanner("Copied device info")
                    } label: {
                        Label("Copy IP & MAC", systemImage: "doc.on.doc")
                    }
                }

                Section {
                    Button(role: liveDevice.isBlocked ? nil : .destructive) {
                        Task { await store.toggleBlockDevice(liveDevice) }
                    } label: {
                        Label(
                            liveDevice.isBlocked ? "Remove from Blacklist (Unblock)" : "Add to Blacklist (Block Internet)",
                            systemImage: liveDevice.isBlocked ? "checkmark.shield.fill" : "nosign"
                        )
                    }
                }
            }
            .navigationTitle(liveDevice.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .alert("Rename Device", isPresented: $showRename) {
                TextField("New hostname", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { Task { await store.renameDevice(liveDevice, newName: newName) } }
            }
            .alert("Pin Static IP", isPresented: $showPinIP) {
                TextField("Static IP (e.g. 192.168.1.50)", text: $newIP)
                Button("Cancel", role: .cancel) {}
                Button("Pin IP") { Task { await store.pinStaticIP(liveDevice, ip: newIP) } }
            }
            .alert("Set Internet Curfew (UTC/Router Time)", isPresented: $showTimeControl) {
                TextField("Start (HH:MM:SS)", text: $startTime)
                TextField("Stop (HH:MM:SS)", text: $stopTime)
                Button("Cancel", role: .cancel) {}
                Button("Save Curfew") { Task { await store.addTimeControlRule(device: liveDevice, startTime: startTime, stopTime: stopTime) } }
            }
            .alert("Block Website / App Domain", isPresented: $showBlockSite) {
                TextField("e.g. tiktok.com", text: $siteDomain).textInputAutocapitalization(.never)
                Button("Cancel", role: .cancel) {}
                Button("Block") { Task { await store.blockSiteDomain(siteDomain); siteDomain = "" } }
            }
            .alert("Forward Port to \(liveDevice.ip)", isPresented: $showPortFwd) {
                TextField("Port (e.g. 8080)", text: $fwdPort).keyboardType(.numberPad)
                Button("Cancel", role: .cancel) {}
                Button("Add") {
                    Task { await store.addPortForward(name: "\(liveDevice.name)-\(fwdPort)", proto: "tcp udp", extPort: fwdPort, destIP: liveDevice.ip, intPort: fwdPort); fwdPort = "" }
                }
            }
        }
    }
}

// MARK: - Wi-Fi Editor, QR Code, Channel Scanner & Guest Wi-Fi

struct WiFiEditorSheet: View {
    @Environment(RouterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var qrBand: WiFiConfig? = nil

    var body: some View {
        @Bindable var s = store
        NavigationStack {
            Form {
                wifiSection(cfg: $s.wifi2G)
                wifiSection(cfg: $s.wifi5G)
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
            TextField("Country Code", text: cfg.country)
            Toggle("WMM (Required for N/AC)", isOn: cfg.wmm)
            Toggle("Disable Radio", isOn: cfg.disabled)
            HStack {
                Button("Save & Reload") { Task { await store.saveWiFi(cfg.wrappedValue) } }
                    .buttonStyle(.borderedProminent)
                Spacer()
                Button("Show QR") { qrBand = cfg.wrappedValue }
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
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("Wi-Fi QR Code")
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
    @Environment(RouterStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.isScanningWiFi {
                    ProgressView("Scanning nearby 2.4 GHz & 5 GHz channels...")
                } else if store.scanResults.isEmpty {
                    Text("Tap Rescan to analyze nearby interference.").foregroundStyle(.secondary)
                } else {
                    ForEach(store.scanResults) { entry in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(entry.ssid).font(.headline)
                                Text("\(entry.band) • Channel \(entry.channel)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(entry.signalDbm) dBm")
                                .font(.caption.bold())
                                .foregroundStyle(entry.signalDbm > -70 ? .red : .green)
                        }
                    }
                }
            }
            .navigationTitle("Wi-Fi Channel Analyzer")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Rescan") { Task { await store.scanWiFiChannels() } }.disabled(store.isScanningWiFi)
                }
            }
            .task { await store.scanWiFiChannels() }
        }
    }
}

struct GuestWiFiSheet: View {
    @Environment(RouterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var guestSSID = "Guest-WiFi"
    @State private var guestPass = "guest12345"

    var body: some View {
        NavigationStack {
            Form {
                Section("Create Isolated Guest Wi-Fi") {
                    TextField("Guest SSID", text: $guestSSID)
                    TextField("Guest Password (8+ chars)", text: $guestPass)
                    Button("Create & Reload Wi-Fi") {
                        Task { await store.createGuestWiFi(ssid: guestSSID, password: guestPass); dismiss() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(guestSSID.isEmpty || guestPass.count < 8)
                }
            }
            .navigationTitle("Guest Wi-Fi")
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}
