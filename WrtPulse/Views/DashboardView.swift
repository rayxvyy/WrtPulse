import SwiftUI
import Charts

struct DashboardView: View {
    @EnvironmentObject var store: RouterStore
    @State private var showEditRouter = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusHeader

                    if let banner = store.statusBanner {
                        Text(banner)
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.blue, in: Capsule())
                    }

                    if let err = store.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    }

                    // Live WAN Download / Upload Chart
                    GroupBox {
                        Chart(store.trafficHistory) { pt in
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
                        .frame(height: 170)

                        HStack {
                            Label(String(format: "Down %.2f Mbps", store.trafficHistory.last?.downloadMbps ?? 0), systemImage: "arrow.down.circle.fill")
                                .foregroundStyle(.blue)
                            Spacer()
                            Label(String(format: "Up %.2f Mbps", store.trafficHistory.last?.uploadMbps ?? 0), systemImage: "arrow.up.circle.fill")
                                .foregroundStyle(.green)
                        }
                        .font(.caption.bold())
                        .padding(.top, 4)
                    } label: {
                        Label("Live WAN Throughput", systemImage: "waveform.path.ecg")
                    }

                    // Live Ping Latency Chart
                    GroupBox {
                        Chart(store.trafficHistory) { pt in
                            AreaMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Ping", pt.pingMs)
                            )
                            .foregroundStyle(.orange.opacity(0.22))
                            .interpolationMethod(.catmullRom)

                            LineMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Ping", pt.pingMs)
                            )
                            .foregroundStyle(.orange)
                            .interpolationMethod(.catmullRom)
                        }
                        .frame(height: 120)
                    } label: {
                        HStack {
                            Label("Latency (1.1.1.1)", systemImage: "timer")
                            Spacer()
                            Text(String(format: "%.1f ms", store.trafficHistory.last?.pingMs ?? 0))
                                .font(.caption.bold())
                                .foregroundStyle(.orange)
                        }
                    }

                    // System Health Gauges
                    HStack(spacing: 12) {
                        metricCard("RAM Used", String(format: "%.0f%%", store.metrics.memUsedPercent), .purple)
                        metricCard("Overlay Free", "\(store.metrics.overlayFreeKB / 1024) MB", .teal)
                        metricCard("CPU Load", String(format: "%.2f", store.metrics.load1m), .indigo)
                    }

                    // Active Service Pills
                    HStack(spacing: 8) {
                        servicePill("SQM CAKE", active: store.sqmConfig.enabled)
                        servicePill("DoH", active: store.dnsState.dohRunning)
                        servicePill("AdBlock", active: store.dnsState.adblockEnabled)
                    }

                    // Quick Actions & Config Backup
                    GroupBox("Quick Actions") {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            Button("Reload Wi-Fi") {
                                Task { await store.quickAction("wifi reload", label: "Wi-Fi reloading...") }
                            }
                            Button("Restart WAN") {
                                Task { await store.quickAction("ifup wan", label: "WAN restarted") }
                            }
                            Button("Flush DNS") {
                                Task { await store.quickAction("/etc/init.d/dnsmasq restart", label: "DNS cache flushed") }
                            }
                            Button("Reboot", role: .destructive) {
                                Task { await store.quickAction("reboot", label: "Router rebooting...") }
                            }
                        }
                        .buttonStyle(.borderedProminent)

                        Divider().padding(.vertical, 6)

                        HStack {
                            Button("Generate Config Backup") {
                                Task { await store.exportConfigBackup() }
                            }
                            .buttonStyle(.bordered)
                            Spacer()
                            if let url = store.backupFileURL {
                                ShareLink("Save Archive", item: url)
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("WrtPulse")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showEditRouter = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await store.connectAndStartPolling() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .sheet(isPresented: $showEditRouter) {
                AddRouterView(isSheet: true)
            }
        }
    }

    private var statusHeader: some View {
        HStack {
            Circle()
                .fill(store.route == .disconnected ? .red : .green)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                let displayTitle = !store.metrics.model.isEmpty
                    ? store.metrics.model
                    : (!store.profile.name.isEmpty ? store.profile.name : store.profile.lanHost)
                Text("\(displayTitle) • \(store.route.rawValue)")
                    .font(.subheadline.bold())
                let verText = store.metrics.openwrtVersion.isEmpty ? "Connecting..." : "OpenWrt \(store.metrics.openwrtVersion)"
                Text("\(verText) • Up \(store.metrics.formattedUptime)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func metricCard(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func servicePill(_ title: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Circle().fill(active ? .green : .gray).frame(width: 7, height: 7)
            Text(title).font(.caption2.bold())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: Capsule())
    }
}
