import SwiftUI
import Charts

struct DNSAdBlockView: View {
    @EnvironmentObject var store: RouterStore
    @State private var domainToAllow = ""

    var body: some View {
        NavigationStack {
            List {
                // Live Queries vs Blocked Chart
                Section("Live DNS Queries vs Blocked") {
                    Chart(store.dnsHistory) { pt in
                        BarMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("Queries", pt.totalQueries)
                        )
                        .foregroundStyle(.blue.opacity(0.4))

                        BarMark(
                            x: .value("Time", pt.timestamp),
                            y: .value("Blocked", pt.blockedQueries)
                        )
                        .foregroundStyle(.red)
                    }
                    .frame(height: 165)

                    HStack {
                        Label(String(format: "Blocked: %.1f%%", store.dnsState.blockPercent), systemImage: "shield.fill")
                            .foregroundStyle(.red)
                        Spacer()
                        Label(String(format: "Cache Hit: %.1f%%", store.dnsState.cacheHitPercent), systemImage: "bolt.fill")
                            .foregroundStyle(.green)
                    }
                    .font(.caption.bold())
                }

                // AdBlock-Fast & Cloudflare DoH Controls
                Section("AdBlock-Fast & Cloudflare DoH") {
                    Toggle("AdBlock-Fast Active", isOn: Binding(
                        get: { store.dnsState.adblockEnabled },
                        set: { newVal in Task { await store.toggleAdBlock(enable: newVal) } }
                    ))
                    LabeledContent("Blocked List", value: "\(store.dnsState.blockedDomainCount) domains")
                    LabeledContent("DoH Resolver", value: store.dnsState.dohRunning ? "Cloudflare (\(String(format: "%.1f ms", store.dnsState.dohLatencyMs)))" : "Stopped")

                    Button("Pause AdBlock for 10 Minutes") {
                        Task { await store.pauseAdBlock10Min() }
                    }

                    HStack {
                        TextField("Whitelist domain (e.g. example.com)", text: $domainToAllow)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Allow") {
                            let d = domainToAllow
                            domainToAllow = ""
                            Task { await store.whitelistDomain(d) }
                        }
                        .buttonStyle(.bordered)
                    }
                }

                // Top Blocked Domains
                Section("Top Blocked Domains (Recent)") {
                    if store.dnsState.topBlockedDomains.isEmpty {
                        Text("No blocked queries captured yet. Enable dnsmasq logqueries to populate live stats.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.dnsState.topBlockedDomains) { item in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.domain).font(.caption.bold())
                                    Text("\(item.count) blocked").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Allow") {
                                    Task { await store.whitelistDomain(item.domain) }
                                }
                                .buttonStyle(.bordered)
                                .font(.caption2)
                            }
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
