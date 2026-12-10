import SwiftUI

/// Services Hub (WrtHub-style 4 accordion categories + ALL PRO features + OpenWrt 25.12 tools).
struct ToolsView: View {
    @Environment(RouterStore.self) private var store
    @State private var expNetwork = true
    @State private var expInternet = true
    @State private var expWireless = false
    @State private var expSystem = true
    @State private var showScanner = false
    @State private var showGuestWiFi = false
    @State private var showWiFiEditor = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // 1. Network
                    categoryCard(title: "Network", icon: "globe", color: .blue, count: 6, expanded: $expNetwork) {
                        NavigationLink { FirewallPortForwardsView() } label: {
                            serviceRow("Firewall & Port Forwarding", "NAT redirects & firewall rules", "flame.fill", .orange)
                        }
                        NavigationLink { StaticLeasesView() } label: {
                            serviceRow("DHCP & Static Leases", "Pin permanent LAN IPs by MAC", "list.bullet.rectangle.fill", .indigo)
                        }
                        NavigationLink { WanDNSEditorView() } label: {
                            serviceRow("WAN DNS Settings", "Custom upstream DNS & peer DNS toggle", "server.rack", .teal)
                        }
                        NavigationLink { DiagnosticsView() } label: {
                            serviceRow("Network Diagnostics", "Ping, Traceroute & NSLookup", "stethoscope", .blue)
                        }
                        NavigationLink { SQMView() } label: {
                            serviceRow("Broadband Speed Test", "Cloudflare down/up throughput test", "speedometer", .cyan)
                        }
                        NavigationLink { HealthCheckView() } label: {
                            serviceRow("Network Health Check", "8-point router performance & security score", "heart.text.square.fill", .green)
                        }
                    }

                    // 2. Internet Management
                    categoryCard(title: "Internet Management", icon: "shield.lefthalf.filled", color: .purple, count: 2, expanded: $expInternet) {
                        NavigationLink { SQMView() } label: {
                            serviceRow("SQM CAKE QoS", "Bufferbloat control & per-host fairness", "dial.high.fill", .teal)
                        }
                        NavigationLink { DNSAdBlockView() } label: {
                            serviceRow("AdBlock-Fast & DoH", "Ad blocking, whitelist & encrypted DNS", "hand.raised.fill", .purple)
                        }
                    }

                    // 3. Wireless Extensions
                    categoryCard(title: "Wireless Extensions", icon: "wifi", color: .green, count: 3, expanded: $expWireless) {
                        Button { showScanner = true } label: {
                            serviceRow("Wi-Fi Channel Analyzer", "Scan 2.4G & 5G interference", "dot.radiowaves.left.and.right", .cyan)
                        }
                        Button { showWiFiEditor = true } label: {
                            serviceRow("Transmit Power & Radios", "Edit SSID, channel, country & WMM", "antenna.radiowaves.left.and.right", .green)
                        }
                        Button { showGuestWiFi = true } label: {
                            serviceRow("Guest Wi-Fi & QR Poster", "Create isolated guest SSID", "person.2.wave.2.fill", .purple)
                        }
                    }

                    // 4. System
                    categoryCard(title: "System", icon: "cpu", color: .cyan, count: 6, expanded: $expSystem) {
                        NavigationLink { PackageManagerView() } label: {
                            serviceRow("Package Manager (apk)", "Install, update & remove packages (\(String(format: "%.1f MB", store.metrics.overlayFreeMB)) free)", "shippingbox.fill", .blue)
                        }
                        NavigationLink { StartupServicesView() } label: {
                            serviceRow("Startup Services", "Start, stop & restart router daemons", "play.circle.fill", .green)
                        }
                        NavigationLink { ProcessMonitorView() } label: {
                            serviceRow("Running Processes", "Live CPU & RAM per router process", "list.dash.header.rectangle", .purple)
                        }
                        NavigationLink { LEDConfigView() } label: {
                            serviceRow("LED Status", "Inspect hardware LED indicators", "lightbulb.fill", .yellow)
                        }
                        NavigationLink { UCIEditorView() } label: {
                            serviceRow("Universal UCI Editor", "Edit any /etc/config/* with 90s rollback", "doc.text.magnifyingglass", .indigo)
                        }
                        NavigationLink { KernelLogsView() } label: {
                            serviceRow("System / Kernel Logs", "Searchable live dmesg output", "terminal.fill", .orange)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 124)
            }
            .navigationTitle("Services")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showScanner) { WiFiScannerSheet() }
            .sheet(isPresented: $showGuestWiFi) { GuestWiFiSheet() }
            .sheet(isPresented: $showWiFiEditor) { WiFiEditorSheet() }
        }
    }

    private func categoryCard<Content: View>(
        title: String, icon: String, color: Color, count: Int,
        expanded: Binding<Bool>, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { expanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.18)).frame(width: 34, height: 34)
                        Image(systemName: icon).foregroundStyle(color)
                    }
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Spacer()
                    Text("\(count)").font(.caption.bold()).foregroundStyle(.secondary)
                    Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if expanded.wrappedValue {
                VStack(spacing: 2) {
                    content()
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func serviceRow(_ title: String, _ subtitle: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(color.opacity(0.16)).frame(width: 34, height: 34)
                Image(systemName: icon).font(.system(size: 15)).foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(.primary)
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

// MARK: - Sub-Screens (Health Check, Firewall, Packages, Services, LEDs, UCI, Diagnostics, Logs)

struct HealthCheckView: View {
    @Environment(RouterStore.self) private var store

    var body: some View {
        let report = store.computeHealthCheck()
        List {
            Section {
                VStack(spacing: 8) {
                    Text("\(report.score) / 100")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(report.score >= 80 ? .green : (report.score >= 50 ? .orange : .red))
                    Text("Router Health Score").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            Section("8-Point Diagnostic") {
                ForEach(report.items) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.passed ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(item.passed ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.subheadline.bold())
                            Text(item.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Network Health Check")
    }
}

struct FirewallPortForwardsView: View {
    @Environment(RouterStore.self) private var store
    @State private var name = ""
    @State private var extPort = ""
    @State private var destIP = "192.168.1."
    @State private var intPort = ""
    @State private var proto = "tcp udp"

    var body: some View {
        List {
            Section("Add Port Forward") {
                TextField("Rule Name", text: $name)
                TextField("External Port (e.g. 8080)", text: $extPort).keyboardType(.numberPad)
                TextField("Target LAN IP", text: $destIP).keyboardType(.numbersAndPunctuation)
                TextField("Internal Port (optional)", text: $intPort).keyboardType(.numberPad)
                Button("Add Port Forward") {
                    Task {
                        await store.addPortForward(name: name, proto: proto, extPort: extPort, destIP: destIP, intPort: intPort)
                        name = ""; extPort = ""; intPort = ""
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(extPort.isEmpty || destIP.isEmpty)
            }

            Section("Active Port Forwards (\(store.portForwards.count))") {
                ForEach(store.portForwards) { rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name).font(.subheadline.bold())
                            Text("\(rule.proto.uppercased()) :\(rule.srcDport) → \(rule.destIP):\(rule.destPort)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            Task { await store.deletePortForward(rule) }
                        } label: { Image(systemName: "trash") }
                    }
                }
            }
        }
        .navigationTitle("Port Forwarding")
        .task { await store.loadPortForwards() }
    }
}

struct PackageManagerView: View {
    @Environment(RouterStore.self) private var store
    @State private var search = ""
    @State private var newPkg = ""

    var body: some View {
        List {
            Section("Install Package (\(String(format: "%.1f MB", store.metrics.overlayFreeMB)) free)") {
                HStack {
                    TextField("e.g. tailscale", text: $newPkg).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Install") {
                        let p = newPkg; newPkg = ""
                        Task { await store.runPackageAction(action: "install", packageName: p) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isLoadingPackages || newPkg.isEmpty)
                }
                Button("Update Package Lists") { Task { await store.runPackageAction(action: "update") } }
                    .disabled(store.isLoadingPackages)
                if !store.pkgActionOutput.isEmpty {
                    Text(store.pkgActionOutput).font(.system(.caption2, design: .monospaced))
                }
            }
            Section("Installed (\(store.packages.count))") {
                ForEach(store.packages.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { pkg in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(pkg.name).font(.subheadline.bold())
                            Text(pkg.version).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Remove", role: .destructive) {
                            Task { await store.runPackageAction(action: "remove", packageName: pkg.name) }
                        }
                        .buttonStyle(.bordered).font(.caption)
                    }
                }
            }
        }
        .navigationTitle("Package Manager")
        .searchable(text: $search)
        .task { await store.loadInstalledPackages() }
    }
}

struct StartupServicesView: View {
    @Environment(RouterStore.self) private var store
    var body: some View {
        List(store.services) { svc in
            HStack {
                Circle().fill(svc.running ? .green : .gray).frame(width: 8, height: 8)
                VStack(alignment: .leading) {
                    Text(svc.name).font(.subheadline.bold())
                    Text(svc.enabled ? "Enabled at boot" : "Disabled").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restart") { Task { await store.controlService(svc.name, action: "restart") } }
                    .buttonStyle(.bordered).font(.caption)
            }
        }
        .navigationTitle("Startup Services")
        .task { await store.loadServices() }
    }
}

struct LEDConfigView: View {
    @Environment(RouterStore.self) private var store
    var body: some View {
        List(store.leds) { led in
            HStack {
                Image(systemName: "lightbulb.fill").foregroundStyle(led.brightness > 0 ? .yellow : .gray)
                Text(led.name).font(.subheadline)
                Spacer()
                Text("\(led.brightness) / \(led.maxBrightness)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Hardware LEDs")
        .task { await store.loadLEDs() }
    }
}

struct UCIEditorView: View {
    @Environment(RouterStore.self) private var store
    @State private var selectedConfig = "network"

    var body: some View {
        List {
            Section("Select Config") {
                Picker("File", selection: $selectedConfig) {
                    ForEach(["network", "wireless", "firewall", "dhcp", "sqm", "adblock-fast", "https-dns-proxy", "system"], id: \.self) {
                        Text("/etc/config/\($0)").tag($0)
                    }
                }
                .onChange(of: selectedConfig) { _, newVal in
                    Task { await store.loadUCIConfig(newVal) }
                }
            }
            ForEach(store.uciSections) { sec in
                Section("\(sec.sectionName) (\(sec.sectionType))") {
                    ForEach(sec.options.keys.sorted(), id: \.self) { key in
                        UCIOptionRow(config: selectedConfig, section: sec.sectionName, key: key, initialValue: sec.options[key] ?? "")
                    }
                }
            }
        }
        .navigationTitle("UCI Editor")
        .task { await store.loadUCIConfig(selectedConfig) }
    }
}

struct UCIOptionRow: View {
    @Environment(RouterStore.self) private var store
    let config: String, section: String, key: String
    @State var value: String

    init(config: String, section: String, key: String, initialValue: String) {
        self.config = config; self.section = section; self.key = key
        _value = State(initialValue: initialValue)
    }

    var body: some View {
        HStack {
            Text(key).font(.caption).foregroundStyle(.secondary)
            TextField(key, text: $value).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Save") { Task { await store.saveUCIOption(config: config, section: section, key: key, value: value) } }
                .buttonStyle(.bordered).font(.caption2)
        }
    }
}

struct DiagnosticsView: View {
    @Environment(RouterStore.self) private var store
    @State private var host = ""

    var body: some View {
        List {
            Section("Target Host") {
                TextField("Host or domain", text: $host).textInputAutocapitalization(.never).autocorrectionDisabled()
                HStack(spacing: 10) {
                    Button("Ping") { Task { await store.runPing(host: host) } }
                    Button("NSLookup") { Task { await store.runNslookup(host: host) } }
                    Button("Traceroute") { Task { await store.runTraceroute(host: host) } }
                }
                .buttonStyle(.bordered)
                .disabled(store.isRunningDiag || host.isEmpty)
            }
            if store.isRunningDiag {
                ProgressView("Running diagnostic on router...")
            } else if !store.diagOutput.isEmpty {
                Section("Output") {
                    ScrollView(.horizontal) {
                        Text(store.diagOutput).font(.system(.caption2, design: .monospaced))
                    }
                }
            }
        }
        .navigationTitle("Diagnostics")
        .onAppear { if host.isEmpty { host = store.metrics.primaryDnsTarget ?? "google.com" } }
    }
}

struct KernelLogsView: View {
    @Environment(RouterStore.self) private var store
    @State private var query = ""

    var body: some View {
        ScrollView {
            let text = query.isEmpty
                ? store.kernelLogs
                : store.kernelLogs.split(separator: "\n").filter { $0.localizedCaseInsensitiveContains(query) }.joined(separator: "\n")
            Text(text.isEmpty ? "No logs loaded." : text)
                .font(.system(.caption2, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Kernel Logs")
        .searchable(text: $query, prompt: "Filter logs...")
        .toolbar { Button("Refresh") { Task { await store.refreshKernelLogs() } } }
        .task { await store.refreshKernelLogs() }
    }
}

struct StaticLeasesView: View {
    @Environment(RouterStore.self) private var store
    @State private var name = ""
    @State private var mac = ""
    @State private var ip = "192.168.1."

    var body: some View {
        List {
            Section("Add Static DHCP Lease") {
                TextField("Device Name", text: $name)
                TextField("MAC (AA:BB:CC:DD:EE:FF)", text: $mac).textInputAutocapitalization(.characters).autocorrectionDisabled()
                TextField("Static IP", text: $ip).keyboardType(.numbersAndPunctuation)
                Button("Save Static Lease") {
                    Task {
                        await store.addStaticLease(name: name, mac: mac, ip: ip)
                        name = ""; mac = ""
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.isEmpty || mac.isEmpty || ip.isEmpty)
            }
            Section("Saved Static Leases (\(store.staticLeases.count))") {
                ForEach(store.staticLeases) { lease in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lease.name).font(.subheadline.bold())
                            Text("\(lease.ip) • \(lease.mac)").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            Task { await store.deleteStaticLease(lease) }
                        } label: { Image(systemName: "trash") }
                    }
                }
            }
        }
        .contentMargins(.bottom, 110, for: .scrollContent)
        .navigationTitle("DHCP Static Leases")
        .task { await store.loadStaticLeases() }
    }
}

struct WanDNSEditorView: View {
    @Environment(RouterStore.self) private var store

    var body: some View {
        @Bindable var s = store
        Form {
            Section("WAN Upstream DNS") {
                Toggle("Use ISP Peer DNS", isOn: $s.wanPeerDNS)
                TextField("Custom DNS (space-separated, e.g. 1.1.1.1 1.0.0.1)", text: $s.wanCustomDNS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack(spacing: 8) {
                    Button("Cloudflare") { store.wanPeerDNS = false; store.wanCustomDNS = "1.1.1.1 1.0.0.1" }
                    Button("Google") { store.wanPeerDNS = false; store.wanCustomDNS = "8.8.8.8 8.8.4.4" }
                    Button("Quad9") { store.wanPeerDNS = false; store.wanCustomDNS = "9.9.9.9 149.112.112.112" }
                }
                .buttonStyle(.bordered)
                .font(.caption2)
                Button("Save & Apply WAN DNS") {
                    Task { await store.saveWanDNSConfig() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .contentMargins(.bottom, 110, for: .scrollContent)
        .navigationTitle("WAN DNS Settings")
        .task { await store.loadWanDNSConfig() }
    }
}

struct ProcessMonitorView: View {
    @Environment(RouterStore.self) private var store

    var body: some View {
        List(store.processes) { proc in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(proc.command).font(.system(.caption, design: .monospaced)).lineLimit(1)
                    Text("PID \(proc.pid) • \(proc.user)").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "CPU %.1f%%", proc.cpuPercent)).font(.caption2.bold()).foregroundStyle(.cyan)
                    Text(String(format: "RAM %.1f%%", proc.memPercent)).font(.caption2).foregroundStyle(.purple)
                }
            }
        }
        .contentMargins(.bottom, 110, for: .scrollContent)
        .navigationTitle("Running Processes (\(store.processes.count))")
        .toolbar { Button("Refresh") { Task { await store.loadProcesses() } } }
        .task { await store.loadProcesses() }
    }
}
