import SwiftUI
import Charts

struct RealtimeView: View {
    @Environment(RouterStore.self) private var store
    @State private var subTab = 0 // 0: Traffic, 1: Connections, 2: System
    @State private var windowPoints = 30 // 1m (20), 5m (40), 15m (60)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("Mode", selection: $subTab) {
                        Text("Traffic").tag(0)
                        Text("Connections").tag(1)
                        Text("System").tag(2)
                    }
                    .pickerStyle(.segmented)

                    if subTab == 0 {
                        trafficSection
                    } else if subTab == 1 {
                        connectionsSection
                    } else {
                        systemSection
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 124)
            }
            .navigationTitle("Realtime")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { Task { await store.pollLiveTelemetry() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
    }

    // MARK: - Sub-Tab 1: Traffic (Per-Interface + 1m/5m/15m + Top Devices)

    private var trafficSection: some View {
        VStack(spacing: 14) {
            // Interface Selector Pills (ifb4wan | wan | br-lan | eth0)
            HStack(spacing: 8) {
                ForEach(store.interfaces) { iface in
                    let active = store.selectedTrafficInterface == iface.name
                    Button(iface.name) {
                        store.selectedTrafficInterface = iface.name
                    }
                    .font(.caption.bold())
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(active ? Color.blue : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(active ? .white : .primary)
                }
            }

            let history = Array((store.interfaceTrafficHistory[store.selectedTrafficInterface] ?? []).suffix(windowPoints))
            let latest = history.last
            let peakDl = history.map(\.downloadMbps).max() ?? 0
            let peakUl = history.map(\.uploadMbps).max() ?? 0
            let ifaceObj = store.interfaces.first(where: { $0.name == store.selectedTrafficInterface })

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Download", systemImage: "arrow.down.circle.fill").font(.caption).foregroundStyle(.green)
                        Text(formatRate(latest?.downloadMbps ?? 0)).font(.title3.bold()).foregroundStyle(.green)
                        Text("Peak \(formatRate(peakDl))").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Upload", systemImage: "arrow.up.circle.fill").font(.caption).foregroundStyle(.blue)
                        Text(formatRate(latest?.uploadMbps ?? 0)).font(.title3.bold()).foregroundStyle(.blue)
                        Text("Peak \(formatRate(peakUl))").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                timeframePicker

                Chart(history) { pt in
                    AreaMark(x: .value("Time", pt.timestamp), y: .value("Down", pt.downloadMbps))
                        .foregroundStyle(.green.opacity(0.16))
                    LineMark(x: .value("Time", pt.timestamp), y: .value("Down", pt.downloadMbps))
                        .foregroundStyle(.green)
                    LineMark(x: .value("Time", pt.timestamp), y: .value("Up", pt.uploadMbps))
                        .foregroundStyle(.blue)
                }
                .frame(height: 190)
                .drawingGroup()
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

            // Top Devices Right Now
            VStack(alignment: .leading, spacing: 10) {
                Text("Top Devices Right Now").font(.subheadline.bold())
                let activeDevs = store.devices.filter { ($0.downloadKbps + $0.uploadKbps) > 1 }.prefix(5)
                if activeDevs.isEmpty {
                    Text("No device is using significant bandwidth right now.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(activeDevs.enumerated()), id: \.element.id) { idx, dev in
                        HStack {
                            Text("\(idx + 1)").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 20)
                            VStack(alignment: .leading) {
                                Text(dev.name).font(.subheadline.bold())
                                Text(dev.ip).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text(String(format: "↓ %.0f KB/s", dev.downloadKbps)).font(.caption.bold()).foregroundStyle(.green)
                                Text(String(format: "↑ %.0f KB/s", dev.uploadKbps)).font(.caption2).foregroundStyle(.blue)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

            // Total Traffic Since Boot
            if let ifaceObj {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Total Traffic (\(ifaceObj.name))").font(.subheadline.bold())
                    Text(String(format: "Downloaded: %.2f GB   •   Uploaded: %.2f GB", ifaceObj.rxMB / 1024.0, ifaceObj.txMB / 1024.0))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }

    // MARK: - Sub-Tab 2: Connections (TCP / UDP / Other + Top 10 Flows)

    private var connectionsSection: some View {
        let history = Array(store.connectionHistory.suffix(windowPoints))
        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Connections").font(.subheadline.bold())
                HStack {
                    connCounter("TCP", store.tcpCount, .blue)
                    Spacer()
                    connCounter("UDP", store.udpCount, .green)
                    Spacer()
                    connCounter("Other", store.otherCount, .orange)
                }
                timeframePicker
                Chart(history) { pt in
                    LineMark(x: .value("Time", pt.timestamp), y: .value("TCP", pt.tcp)).foregroundStyle(.blue)
                    LineMark(x: .value("Time", pt.timestamp), y: .value("UDP", pt.udp)).foregroundStyle(.green)
                    LineMark(x: .value("Time", pt.timestamp), y: .value("Other", pt.other)).foregroundStyle(.orange)
                }
                .frame(height: 175)
                .drawingGroup()
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

            // Top 10 Connections by Traffic
            VStack(alignment: .leading, spacing: 10) {
                Text("Top Connections by Traffic").font(.subheadline.bold())
                Text("\(store.metrics.totalConnections) active connections, top 10 by bytes")
                    .font(.caption2).foregroundStyle(.secondary)
                if store.topFlows.isEmpty {
                    Text("No active flows reported yet.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(store.topFlows) { flow in
                        HStack(spacing: 8) {
                            Text(flow.proto)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background((flow.proto == "UDP" ? Color.blue : Color.green).opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(flow.proto == "UDP" ? .blue : .green)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(flow.src).font(.system(.caption2, design: .monospaced))
                                Text("→ \(flow.dst)").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(flow.formattedSize).font(.caption.bold())
                        }
                        Divider().opacity(0.25)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    // MARK: - Sub-Tab 3: System (CPU + Memory + Load with 4-Core Limit)

    private var systemSection: some View {
        let history = Array(store.systemHistory.suffix(windowPoints))
        return VStack(spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                sysTile("CPU", String(format: "%.0f%%", store.metrics.cpuUsagePercent), "\(store.metrics.cpuCores) cores", .blue)
                sysTile("Memory", String(format: "%.0f%%", store.metrics.memUsedPercent), String(format: "%.0f / %.0f MB", store.metrics.memUsedMB, store.metrics.memTotalMB), .purple)
                sysTile("Load (1m)", String(format: "%.2f", store.metrics.load1m), String(format: "5m %.2f • 15m %.2f", store.metrics.load5m, store.metrics.load15m), .orange)
                sysTile("Overlay Free", String(format: "%.1f MB", store.metrics.overlayFreeMB), String(format: "%.0f%% used", store.metrics.overlayUsedPercent), .teal)
            }

            timeframePicker

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Label("CPU %", systemImage: "circle.fill").font(.caption2).foregroundStyle(.cyan)
                    Label("Memory %", systemImage: "circle.fill").font(.caption2).foregroundStyle(.purple)
                }
                Chart(history) { pt in
                    LineMark(x: .value("Time", pt.timestamp), y: .value("CPU", pt.cpuPercent)).foregroundStyle(.cyan)
                    LineMark(x: .value("Time", pt.timestamp), y: .value("Mem", pt.memPercent)).foregroundStyle(.purple)
                }
                .chartYScale(domain: 0...100)
                .frame(height: 155)
                .drawingGroup()
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Label("1m", systemImage: "circle.fill").font(.caption2).foregroundStyle(.red)
                    Label("5m", systemImage: "circle.fill").font(.caption2).foregroundStyle(.orange)
                    Label("15m", systemImage: "circle.fill").font(.caption2).foregroundStyle(.blue)
                }
                Chart {
                    RuleMark(y: .value("Limit", Double(store.metrics.cpuCores)))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        .foregroundStyle(.red.opacity(0.8))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("\(store.metrics.cpuCores)-core limit").font(.caption2).foregroundStyle(.red)
                        }
                    ForEach(history) { pt in
                        LineMark(x: .value("Time", pt.timestamp), y: .value("1m", pt.load1m)).foregroundStyle(.red)
                        LineMark(x: .value("Time", pt.timestamp), y: .value("5m", pt.load5m)).foregroundStyle(.orange)
                        LineMark(x: .value("Time", pt.timestamp), y: .value("15m", pt.load15m)).foregroundStyle(.blue)
                    }
                }
                .frame(height: 155)
                .drawingGroup()
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private var timeframePicker: some View {
        Picker("Window", selection: $windowPoints) {
            Text("1m").tag(20)
            Text("5m").tag(40)
            Text("15m").tag(60)
        }
        .pickerStyle(.segmented)
    }

    private func connCounter(_ label: String, _ count: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.bold()).foregroundStyle(color)
            Text("\(count)").font(.title2.bold())
        }
    }

    private func sysTile(_ title: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).foregroundStyle(color)
            Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func formatRate(_ mbps: Double) -> String {
        if mbps >= 1.0 { return String(format: "%.1f Mbps", mbps) }
        return String(format: "%.0f KB/s", mbps * 125.0)
    }
}
