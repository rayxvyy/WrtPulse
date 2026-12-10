import SwiftUI
import Charts

struct DNSAdBlockView: View {
    @EnvironmentObject var store: RouterStore
    @State private var domainToAllow = ""

    var body: some View {
        NavigationStack {
            List {
                // Live DNS Response Latency Chart (to router's actual configured DNS)
                Section("Live DNS Response Latency (ms)") {
                    if store.trafficHistory.isEmpty {
                        Text("Collecting live DNS latency...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Chart(store.trafficHistory) { pt in
                            AreaMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("ms", pt.pingMs)
                            )
                            .foregroundStyle(.cyan.opacity(0.22))
                            .interpolationMethod(.catmullRom)

                            LineMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("ms", pt.pingMs)
                            )
                            .foregroundStyle(.cyan)
                            .interpolationMethod(.catmullRom)
                        }
                        .frame(height: 155)
                    }

                    HStack {
                        Label(store.metrics.primaryDnsTarget ?? "No WAN DNS", systemImage: "server.rack")
                            .foregroundStyle(.cyan)
                        Spacer()
                        Text(String(format: "%.1f ms", store.dnsState.dohLatencyMs))
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                    }
                    .font(.caption)
                }

                // AdBlock-Fast Native Controls
                if store.dnsState.adblockInstalled {
                    Section("AdBlock-Fast \(store.dnsState.adblockVersion)") {
                        Toggle("AdBlock-Fast Running", isOn: Binding(
                            get: { store.dnsState.adblockRunning },
                            set: { val in Task { await store.toggleAdBlock(enable: val) } }
                        ))
                        LabeledContent("Blocked Domains", value: "\(store.dnsState.blockedDomainCount)")
                        if !store.dnsState.adblockStatusText.isEmpty {
                            Text(store.dnsState.adblockStatusText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 10) {
                            Button("Pause") { Task { await store.pauseAdBlock() } }
                                .buttonStyle(.bordered)
                            Button("Reload Lists") { Task { await store.reloadAdBlock() } }
                                .buttonStyle(.bordered)
                        }

                        HStack {
                            TextField("Whitelist domain...", text: $domainToAllow)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Allow") {
                                let d = domainToAllow
                                domainToAllow = ""
                                Task { await store.whitelistDomain(d) }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    Section("AdBlock-Fast") {
                        Text("AdBlock-Fast is not installed on this router.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                // DNS-over-HTTPS Native Controls
                if store.dnsState.dohInstalled {
                    Section("DNS-over-HTTPS \(store.dnsState.dohVersion)") {
                        Toggle("HTTPS DNS Proxy Running", isOn: Binding(
                            get: { store.dnsState.dohRunning },
                            set: { val in Task { await store.toggleDoH(enable: val) } }
                        ))
                        if !store.dnsState.dohResolver.isEmpty {
                            LabeledContent("Resolver", value: store.dnsState.dohResolver)
                        }
                        if !store.metrics.activeDnsServers.isEmpty {
                            LabeledContent("WAN DNS", value: store.metrics.activeDnsServers.joined(separator: ", "))
                        }
                    }
                }
            }
            .navigationTitle("DNS & AdBlock")
            .toolbar {
                Button("Refresh") { Task { await store.loadAdBlockDoH() } }
            }
        }
    }
}
