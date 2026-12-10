import SwiftUI
import Charts

struct DashboardView: View {
    @EnvironmentObject var store: RouterStore
    @State private var showEditRouter = false
    @State private var confirmReboot = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusHeader

                    if let banner = store.statusBanner {
                        Text(banner)
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.blue.gradient, in: Capsule())
                            .transition(.opacity)
                    }

                    if let err = store.errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                            Text(err).font(.caption).foregroundStyle(.red)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }

                    // Live WAN Throughput Chart
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Live WAN Throughput", systemImage: "waveform.path.ecg")
                                .font(.subheadline.bold())
                            Spacer()
                            if !store.metrics.wanIP.isEmpty {
                                Text(store.metrics.wanIP)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Chart(store.trafficHistory) { pt in
                            AreaMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Download", pt.downloadMbps)
                            )
                            .foregroundStyle(.blue.opacity(0.18))
                            .interpolationMethod(.catmullRom)

                            LineMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Download", pt.downloadMbps)
                            )
                            .foregroundStyle(.blue)
                            .interpolationMethod(.catmullRom)

                            LineMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Upload", pt.uploadMbps)
                            )
                            .foregroundStyle(.green)
                            .interpolationMethod(.catmullRom)
                        }
                        .frame(height: 165)

                        HStack {
                            Label(String(format: "Down %.2f Mbps", store.trafficHistory.last?.downloadMbps ?? 0), systemImage: "arrow.down.circle.fill")
                                .foregroundStyle(.blue)
                            Spacer()
                            Label(String(format: "Up %.2f Mbps", store.trafficHistory.last?.uploadMbps ?? 0), systemImage: "arrow.up.circle.fill")
                                .foregroundStyle(.green)
                        }
                        .font(.caption.bold())
                    }
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))

                    // Dynamic Router-DNS Latency Chart (only shows router's actual configured DNS)
                    if let dnsTarget = store.metrics.primaryDnsTarget, !dnsTarget.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Latency (\(dnsTarget))", systemImage: "timer")
                                    .font(.subheadline.bold())
                                Spacer()
                                Text(String(format: "%.1f ms", store.trafficHistory.last?.pingMs ?? 0))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.orange)
                            }

                            Chart(store.trafficHistory) { pt in
                                AreaMark(
                                    x: .value("Time", pt.timestamp),
                                    y: .value("Ping", pt.pingMs)
                                )
                                .foregroundStyle(.orange.opacity(0.2))
                                .interpolationMethod(.catmullRom)

                                LineMark(
                                    x: .value("Time", pt.timestamp),
                                    y: .value("Ping", pt.pingMs)
                                )
                                .foregroundStyle(.orange)
                                .interpolationMethod(.catmullRom)
                            }
                            .frame(height: 110)
                        }
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }

                    // System Health Cards
                    HStack(spacing: 10) {
                        metricCard("RAM Used", String(format: "%.0f%%", store.metrics.memUsedPercent), "memorychip", .purple)
                        metricCard("Overlay Free", String(format: "%.1f MB", store.metrics.overlayFreeMB), "internaldrive", .teal)
                        metricCard("CPU Load", String(format: "%.2f", store.metrics.load1m), "cpu", .indigo)
                    }

                    // Active Services Detected on Router
                    HStack(spacing: 8) {
                        servicePill("SQM CAKE", active: store.sqmRunning)
                        if store.dnsState.dohInstalled {
                            servicePill("DoH", active: store.dnsState.dohRunning)
                        }
                        if store.dnsState.adblockInstalled {
                            servicePill("AdBlock", active: store.dnsState.adblockRunning)
                        }
                    }

                    // Modern iOS Quick Actions Grid
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Quick Actions")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            modernActionTile(title: "Reload Wi-Fi", subtitle: "Refresh radios", icon: "wifi", color: .blue) {
                                Task { await store.reloadWiFi() }
                            }
                            modernActionTile(title: "Restart WAN", subtitle: "Renew IP", icon: "globe", color: .teal) {
                                Task { await store.restartWAN() }
                            }
                            modernActionTile(title: "Flush DNS", subtitle: "Clear cache", icon: "bolt.shield", color: .indigo) {
                                Task { await store.flushDNS() }
                            }
                            modernActionTile(title: "Reboot", subtitle: "Restart router", icon: "power", color: .red) {
                                confirmReboot = true
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("WrtPulse")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showEditRouter = true } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.connectAndStartPolling() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .sheet(isPresented: $showEditRouter) {
                AddRouterView(isSheet: true)
            }
            .alert("Reboot Router?", isPresented: $confirmReboot) {
                Button("Cancel", role: .cancel) {}
                Button("Reboot", role: .destructive) {
                    Task { await store.rebootRouter() }
                }
            } message: {
                Text("Your Wi-Fi and internet will disconnect for about 1–2 minutes while OpenWrt restarts.")
            }
        }
    }

    private var statusHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((store.route == .disconnected ? Color.red : Color.green).opacity(0.2))
                    .frame(width: 34, height: 34)
                Circle()
                    .fill(store.route == .disconnected ? .red : .green)
                    .frame(width: 11, height: 11)
            }
            VStack(alignment: .leading, spacing: 2) {
                let title = !store.metrics.model.isEmpty
                    ? store.metrics.model
                    : (!store.profile.name.isEmpty ? store.profile.name : store.profile.lanHost)
                Text("\(title) • \(store.route.rawValue)")
                    .font(.subheadline.bold())
                let ver = store.metrics.openwrtVersion.isEmpty ? "Connecting..." : "OpenWrt \(store.metrics.openwrtVersion)"
                Text("\(ver) • Up \(store.metrics.formattedUptime)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func metricCard(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color)
            Text(value)
                .font(.headline)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func servicePill(_ title: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Circle().fill(active ? .green : .gray).frame(width: 8, height: 8)
            Text(title).font(.caption.bold())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func modernActionTile(title: String, subtitle: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(color.opacity(0.18))
                        .frame(width: 38, height: 38)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
