import SwiftUI
import Charts

struct DNSAdBlockView: View {
    @Environment(RouterStore.self) private var store
    @State private var domainToAllow = ""
    @State private var domainToBlock = ""

    var body: some View {
        List {
            Section("Live DNS Response Latency (ms)") {
                let hist = store.interfaceTrafficHistory["wan"] ?? []
                if hist.isEmpty {
                    Text("Collecting live DNS latency...").font(.caption).foregroundStyle(.secondary)
                } else {
                    Chart(hist.suffix(30)) { pt in
                        AreaMark(x: .value("Time", pt.timestamp), y: .value("ms", pt.pingMs))
                            .foregroundStyle(.cyan.opacity(0.22))
                        LineMark(x: .value("Time", pt.timestamp), y: .value("ms", pt.pingMs))
                            .foregroundStyle(.cyan)
                    }
                    .frame(height: 150)
                    .drawingGroup()
                }
                HStack {
                    Label(store.metrics.primaryDnsTarget ?? "No WAN DNS", systemImage: "server.rack").foregroundStyle(.cyan)
                    Spacer()
                    Text(String(format: "%.1f ms", store.dnsState.dohLatencyMs)).font(.caption.bold()).foregroundStyle(.orange)
                }
                .font(.caption)
            }

            if store.dnsState.adblockInstalled {
                Section("AdBlock-Fast \(store.dnsState.adblockVersion)") {
                    Toggle("AdBlock-Fast Running", isOn: Binding(
                        get: { store.dnsState.adblockRunning },
                        set: { val in Task { await store.toggleAdBlock(enable: val) } }
                    ))
                    LabeledContent("Blocked Domains", value: "\(store.dnsState.blockedDomainCount)")
                    if !store.dnsState.adblockStatusText.isEmpty {
                        Text(store.dnsState.adblockStatusText).font(.caption2).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Button("Pause") { Task { await store.pauseAdBlock() } }.buttonStyle(.bordered)
                        Button("Reload Lists") { Task { await store.reloadAdBlock() } }.buttonStyle(.bordered)
                    }
                    HStack {
                        TextField("Whitelist domain...", text: $domainToAllow).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Allow") { let d = domainToAllow; domainToAllow = ""; Task { await store.whitelistDomain(d) } }.buttonStyle(.borderedProminent)
                    }
                    HStack {
                        TextField("Block domain...", text: $domainToBlock).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Block") { let d = domainToBlock; domainToBlock = ""; Task { await store.blockSiteDomain(d) } }.buttonStyle(.bordered).tint(.red)
                    }
                }
            }

            if store.dnsState.dohInstalled {
                Section("DNS-over-HTTPS \(store.dnsState.dohVersion)") {
                    Toggle("HTTPS DNS Proxy Running", isOn: Binding(
                        get: { store.dnsState.dohRunning },
                        set: { val in Task { await store.toggleDoH(enable: val) } }
                    ))
                    if !store.dnsState.dohResolver.isEmpty { LabeledContent("Resolver", value: store.dnsState.dohResolver) }
                    if !store.metrics.activeDnsServers.isEmpty { LabeledContent("WAN DNS", value: store.metrics.activeDnsServers.joined(separator: ", ")) }
                }
            }
        }
        .navigationTitle("AdBlock & DoH")
        .toolbar { Button("Refresh") { Task { await store.loadAdBlockDoH() } } }
    }
}
