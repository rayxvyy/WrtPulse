import SwiftUI

struct DashboardView: View {
    @Environment(RouterStore.self) private var store
    @State private var showRouterSwitcher = false
    @State private var showWiFiEditor = false
    @State private var showScanner = false
    @State private var showGuestWiFi = false
    @State private var confirmReboot = false

    @State private var expandSystemInfo = true
    @State private var expandPorts = false
    @State private var expandWiFi = true
    @State private var expandStorage = false
    @State private var expandQuickActions = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let banner = store.statusBanner {
                        Text(banner)
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.blue.gradient, in: Capsule())
                    }

                    if let err = store.errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                            Text(err).font(.caption).foregroundStyle(.red)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    }

                    // 2x3 Tinted Glass Stat Grid (WrtHub style)
                    let wanStat = store.interfaces.first(where: { $0.name == "wan" })
                    let onlineCount = store.devices.filter(\.isOnline).count
                    let latestPing = store.interfaceTrafficHistory["wan"]?.last?.pingMs ?? 0

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        tintedCard(
                            title: "CPU",
                            icon: "cpu",
                            value: String(format: "%.0f%%", store.metrics.cpuUsagePercent),
                            subtitle: "\(store.metrics.cpuCores) cores • load \(String(format: "%.2f", store.metrics.load1m))",
                            tint: .blue
                        )
                        tintedCard(
                            title: "Memory",
                            icon: "memorychip",
                            value: String(format: "%.0f%%", store.metrics.memUsedPercent),
                            subtitle: String(format: "%.0f/%.0f MB", store.metrics.memUsedMB, store.metrics.memTotalMB),
                            tint: .green
                        )
                        tintedCard(
                            title: "Connections",
                            icon: "arrow.left.arrow.right",
                            value: "\(store.metrics.totalConnections)",
                            subtitle: String(format: "%.1f%% of limit", store.metrics.connectionPercent),
                            tint: .mint
                        )
                        tintedCard(
                            title: "Devices",
                            icon: "laptopcomputer.and.iphone",
                            value: "\(onlineCount)",
                            subtitle: "Online Devices",
                            tint: .purple
                        )
                        tintedCard(
                            title: "Speed",
                            icon: "speedometer",
                            value: formatSpeed(wanStat?.downloadMbps ?? 0),
                            subtitle: "↑ \(formatSpeed(wanStat?.uploadMbps ?? 0))",
                            tint: .cyan
                        )
                        tintedCard(
                            title: "Latency",
                            icon: "waveform.path.ecg",
                            value: store.metrics.primaryDnsTarget != nil ? String(format: "%.0f ms", latestPing) : "—",
                            subtitle: store.metrics.primaryDnsTarget ?? "No WAN DNS",
                            tint: .orange
                        )
                    }

                    // At a Glance (WAN IP + Uptime + Active Service Dots)
                    VStack(alignment: .leading, spacing: 10) {
                        Label("At a Glance", systemImage: "eye.fill")
                            .font(.subheadline.bold())
                        HStack(spacing: 10) {
                            glanceTile(icon: "globe", title: "WAN IP", value: store.metrics.wanIP.isEmpty ? "—" : store.metrics.wanIP)
                            glanceTile(icon: "clock", title: "Uptime", value: store.metrics.formattedUptime)
                        }
                        HStack(spacing: 8) {
                            servicePill("SQM CAKE", active: store.sqmRunning)
                            if store.dnsState.dohInstalled { servicePill("DoH", active: store.dnsState.dohRunning) }
                            if store.dnsState.adblockInstalled { servicePill("AdBlock", active: store.dnsState.adblockRunning) }
                        }
                    }
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

                    // Collapsible: System Info
                    accordionCard(title: "System Info", icon: "server.rack", color: .blue, expanded: $expandSystemInfo) {
                        infoRow("Hostname", store.metrics.hostname)
                        infoRow("Model", store.metrics.model)
                        infoRow("Processor", store.metrics.processor)
                        infoRow("Firmware", store.metrics.openwrtVersion.isEmpty ? "—" : "OpenWrt \(store.metrics.openwrtVersion)")
                        infoRow("Kernel", store.metrics.kernel)
                        infoRow("Load", String(format: "%.2f, %.2f, %.2f", store.metrics.load1m, store.metrics.load5m, store.metrics.load15m))
                    }

                    // Collapsible: Network Ports
                    accordionCard(title: "Network Ports", icon: "cable.connector", color: .teal, expanded: $expandPorts) {
                        ForEach(store.interfaces) { iface in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(iface.name).font(.subheadline.bold())
                                    Text(String(format: "↓ %.1f MB  ↑ %.1f MB", iface.rxMB, iface.txMB))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(iface.up ? "UP" : "DOWN")
                                        .font(.caption2.bold())
                                        .foregroundStyle(iface.up ? .green : .red)
                                    Text(String(format: "Total: %.2f GB", iface.totalGB))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    // Collapsible: Wi-Fi
                    accordionCard(title: "Wi-Fi", icon: "wifi", color: .cyan, expanded: $expandWiFi) {
                        wifiSummaryRow(store.wifi2G, badge: "2.4G", color: .teal)
                        Divider().opacity(0.3)
                        wifiSummaryRow(store.wifi5G, badge: "5G", color: .green)

                        HStack(spacing: 10) {
                            Button { showScanner = true } label: {
                                Label("Scan", systemImage: "dot.radiowaves.left.and.right")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)

                            Button { showGuestWiFi = true } label: {
                                Label("Guest Wi-Fi", systemImage: "person.2.wave.2")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.purple)
                        }
                        .padding(.top, 6)
                    }

                    // Collapsible: Storage
                    accordionCard(title: "Storage", icon: "internaldrive", color: .indigo, expanded: $expandStorage) {
                        storageBar("Writable layer (Overlay)", usedMB: store.metrics.overlayTotalMB - store.metrics.overlayFreeMB, totalMB: store.metrics.overlayTotalMB, freeMB: store.metrics.overlayFreeMB, pct: store.metrics.overlayUsedPercent, color: .green)
                        if store.metrics.tmpTotalMB > 0 {
                            Divider().opacity(0.3)
                            storageBar("Temporary storage (/tmp)", usedMB: store.metrics.tmpTotalMB - store.metrics.tmpFreeMB, totalMB: store.metrics.tmpTotalMB, freeMB: store.metrics.tmpFreeMB, pct: store.metrics.tmpUsedPercent, color: .blue)
                        }
                    }

                    // Collapsible: Quick Actions
                    accordionCard(title: "Quick Actions", icon: "bolt.fill", color: .orange, expanded: $expandQuickActions) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            actionTile("Reload Wi-Fi", "Refresh radios", "wifi", .blue) { Task { await store.reloadWiFi() } }
                            actionTile("Restart WAN", "Renew lease", "globe", .teal) { Task { await store.restartWAN() } }
                            actionTile("Flush DNS", "Clear cache", "bolt.shield", .indigo) { Task { await store.flushDNS() } }
                            actionTile("Reboot", "Restart router", "power", .red) { confirmReboot = true }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 124)
            }
            .navigationTitle("Overview (\(store.activeProfile.displayName))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showRouterSwitcher = true } label: {
                        Image(systemName: "arrow.left.arrow.right.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.connectAndStartPolling() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .sheet(isPresented: $showRouterSwitcher) { RouterSwitcherSheet() }
            .sheet(isPresented: $showWiFiEditor) { WiFiEditorSheet() }
            .sheet(isPresented: $showScanner) { WiFiScannerSheet() }
            .sheet(isPresented: $showGuestWiFi) { GuestWiFiSheet() }
            .alert("Reboot Router?", isPresented: $confirmReboot) {
                Button("Cancel", role: .cancel) {}
                Button("Reboot", role: .destructive) { Task { await store.rebootRouter() } }
            } message: {
                Text("Wi-Fi and internet will disconnect for 1–2 minutes while OpenWrt restarts.")
            }
        }
    }

    private func formatSpeed(_ mbps: Double) -> String {
        if mbps >= 1.0 { return String(format: "%.1f Mbps", mbps) }
        return String(format: "%.0f KB/s", mbps * 125.0)
    }

    private func tintedCard(title: String, icon: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption).foregroundStyle(tint)
                Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(tint.opacity(0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(tint.opacity(0.22), lineWidth: 0.8)
                )
        )
    }

    private func glanceTile(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private func servicePill(_ title: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Circle().fill(active ? .green : .gray).frame(width: 7, height: 7)
            Text(title).font(.caption2.bold())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.06), in: Capsule())
    }

    private func accordionCard<Content: View>(
        title: String,
        icon: String,
        color: Color,
        expanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    expanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .foregroundStyle(color)
                        .frame(width: 24)
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if expanded.wrappedValue {
                VStack(alignment: .leading, spacing: 8) {
                    content()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value.isEmpty ? "—" : value).font(.caption.bold()).lineLimit(1)
        }
    }

    private func wifiSummaryRow(_ cfg: WiFiConfig, badge: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(cfg.disabled ? .gray : .green).frame(width: 8, height: 8)
                Text(cfg.ssid.isEmpty ? cfg.bandLabel : cfg.ssid).font(.subheadline.bold())
                Spacer()
                Text(badge)
                    .font(.caption2.bold())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(color.opacity(0.2), in: Capsule())
                    .foregroundStyle(color)
                Button { showWiFiEditor = true } label: {
                    Image(systemName: "pencil.circle.fill").foregroundStyle(.blue)
                }
            }
            HStack {
                VStack(alignment: .leading) { Text("Channel").font(.caption2).foregroundStyle(.secondary); Text(cfg.channel).font(.caption.bold()) }
                Spacer()
                VStack(alignment: .leading) { Text("Encryption").font(.caption2).foregroundStyle(.secondary); Text(cfg.encryption.uppercased()).font(.caption.bold()) }
                Spacer()
                VStack(alignment: .trailing) { Text("Devices").font(.caption2).foregroundStyle(.secondary); Text("\(cfg.clientCount)").font(.caption.bold()) }
            }
        }
        .padding(.vertical, 4)
    }

    private func storageBar(_ title: String, usedMB: Double, totalMB: Double, freeMB: Double, pct: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.bold())
                Spacer()
                Text(String(format: "%.1f%%", pct)).font(.caption.bold()).foregroundStyle(color)
            }
            ProgressView(value: min(1.0, max(0.0, pct / 100.0)))
                .tint(color)
            HStack {
                Text(String(format: "Total: %.0f MB", totalMB))
                Spacer()
                Text(String(format: "Used: %.0f MB", usedMB))
                Spacer()
                Text(String(format: "Free: %.1f MB", freeMB))
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func actionTile(_ title: String, _ subtitle: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.18)).frame(width: 34, height: 34)
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.caption.bold()).foregroundStyle(.primary)
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(10)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
