import SwiftUI
import Charts

struct DNSAdBlockView: View {
    @Environment(RouterStore.self) private var store
    @State private var domainToAllow = ""
    @State private var domainToBlock = ""
    @State private var showAddList = false
    @State private var newListName = ""
    @State private var newListURL = ""
    @State private var showAddDoH = false
    @State private var customDoHURL = ""
    @State private var customDoHBoot = ""

    var body: some View {
        List {
            // Live DNS Response Latency Chart
            Section("Live DNS Latency (ms)") {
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
                    .frame(height: 140)
                    .drawingGroup()
                }
                HStack {
                    Label(store.metrics.primaryDnsTarget ?? "No WAN DNS", systemImage: "server.rack").foregroundStyle(.cyan)
                    Spacer()
                    Text(String(format: "%.1f ms", store.dnsState.dohLatencyMs)).font(.caption.bold()).foregroundStyle(.orange)
                }
                .font(.caption)
            }

            // FULL AdBlock-Fast Webpage-Level Controls
            if store.dnsState.adblockInstalled {
                Section("AdBlock-Fast \(store.dnsState.adblockVersion)") {
                    Toggle("Enable AdBlock-Fast", isOn: Binding(
                        get: { store.dnsState.adblockRunning },
                        set: { val in Task { await store.toggleAdBlock(enable: val) } }
                    ))
                    Toggle("Force Router DNS (Port 53/853)", isOn: Binding(
                        get: { store.dnsState.adblockForceDNS },
                        set: { val in Task { await store.setAdBlockForceDNS(val) } }
                    ))
                    LabeledContent("DNS Service", value: store.dnsState.adblockDNSService)
                    LabeledContent("Blocked Domains", value: "\(store.dnsState.blockedDomainCount)")
                    if !store.dnsState.adblockStatusText.isEmpty {
                        Text(store.dnsState.adblockStatusText).font(.caption2).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Button("Pause") { Task { await store.pauseAdBlock() } }.buttonStyle(.bordered)
                        Button("Reload Lists") { Task { await store.reloadAdBlock() } }.buttonStyle(.bordered)
                    }
                }

                // Blocklists (Toggle / Add / Delete!)
                Section {
                    ForEach(store.dnsState.blocklists) { list in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(list.name).font(.subheadline.bold())
                                Text(list.url).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { list.enabled },
                                set: { val in Task { await store.toggleAdBlockList(list, enabled: val) } }
                            ))
                            .labelsHidden()
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                Task { await store.deleteAdBlockList(list) }
                            }
                        }
                    }
                    Button { showAddList = true } label: {
                        Label("Add Custom Blocklist URL", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("Blocklists (\(store.dnsState.blocklists.filter(\.enabled).count) active / \(store.dnsState.blocklists.count) total)")
                }

                // Allowed (Whitelist) Domains
                Section("Allowed Domains (Whitelist)") {
                    HStack {
                        TextField("Add domain to allow...", text: $domainToAllow)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Add") {
                            let d = domainToAllow; domainToAllow = ""
                            Task { await store.whitelistDomain(d) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    ForEach(store.dnsState.allowedDomains, id: \.self) { dom in
                        Text(dom).font(.caption)
                            .swipeActions {
                                Button("Remove", role: .destructive) {
                                    Task { await store.removeAllowedDomain(dom) }
                                }
                            }
                    }
                }

                // Blocked (Blacklist) Domains
                Section("Custom Blocked Domains") {
                    HStack {
                        TextField("Add domain to block...", text: $domainToBlock)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Block") {
                            let d = domainToBlock; domainToBlock = ""
                            Task { await store.blockSiteDomain(d) }
                        }
                        .buttonStyle(.bordered).tint(.red)
                    }
                    ForEach(store.dnsState.blockedDomains, id: \.self) { dom in
                        Text(dom).font(.caption)
                            .swipeActions {
                                Button("Remove", role: .destructive) {
                                    Task { await store.removeBlockedDomain(dom) }
                                }
                            }
                    }
                }
            }

            // FULL DNS-over-HTTPS (https-dns-proxy) Controls
            if store.dnsState.dohInstalled {
                Section("DNS-over-HTTPS \(store.dnsState.dohVersion)") {
                    Toggle("HTTPS DNS Proxy Running", isOn: Binding(
                        get: { store.dnsState.dohRunning },
                        set: { val in Task { await store.toggleDoH(enable: val) } }
                    ))
                    Toggle("Force Router DNS", isOn: Binding(
                        get: { store.dnsState.dohForceDNS },
                        set: { val in Task { await store.setDoHOptions(forceDNS: val, ipv4Only: store.dnsState.dohIPv4Only) } }
                    ))
                    Toggle("IPv4 Only", isOn: Binding(
                        get: { store.dnsState.dohIPv4Only },
                        set: { val in Task { await store.setDoHOptions(forceDNS: store.dnsState.dohForceDNS, ipv4Only: val) } }
                    ))
                }

                Section("Active DoH Resolvers (\(store.dnsState.dohInstances.count))") {
                    ForEach(store.dnsState.dohInstances) { inst in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(inst.resolverURL).font(.subheadline.bold()).lineLimit(1)
                            Text("Bootstrap: \(inst.bootstrapDNS) • Port :\(inst.listenPort)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                Task { await store.deleteDoHInstance(inst) }
                            }
                        }
                    }
                    Button { showAddDoH = true } label: {
                        Label("Add DoH Provider (Cloudflare / Quad9 / AdGuard)", systemImage: "plus.circle.fill")
                    }
                }
            }
        }
        .contentMargins(.bottom, 110, for: .scrollContent)
        .navigationTitle("AdBlock & DoH")
        .toolbar { Button("Refresh") { Task { await store.loadAdBlockDoH() } } }
        .task { await store.loadAdBlockDoH() }
        .alert("Add Custom Blocklist", isPresented: $showAddList) {
            TextField("List Name (e.g. OISD Small)", text: $newListName)
            TextField("https://...", text: $newListURL).textInputAutocapitalization(.never)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                Task { await store.addAdBlockList(name: newListName, url: newListURL); newListName = ""; newListURL = "" }
            }
        }
        .sheet(isPresented: $showAddDoH) {
            NavigationStack {
                Form {
                    Section("1-Tap Presets") {
                        Button("Cloudflare (1.1.1.1)") {
                            Task { await store.addDoHInstance(resolverURL: "https://cloudflare-dns.com/dns-query", bootstrapDNS: "1.1.1.1,1.0.0.1"); showAddDoH = false }
                        }
                        Button("Quad9 Security (9.9.9.9)") {
                            Task { await store.addDoHInstance(resolverURL: "https://dns.quad9.net/dns-query", bootstrapDNS: "9.9.9.9,149.112.112.112"); showAddDoH = false }
                        }
                        Button("AdGuard DNS (Ad-Blocking)") {
                            Task { await store.addDoHInstance(resolverURL: "https://dns.adguard-dns.com/dns-query", bootstrapDNS: "94.140.14.14,94.140.15.15"); showAddDoH = false }
                        }
                        Button("Google (8.8.8.8)") {
                            Task { await store.addDoHInstance(resolverURL: "https://dns.google/dns-query", bootstrapDNS: "8.8.8.8,8.8.4.4"); showAddDoH = false }
                        }
                    }
                    Section("Custom DoH Resolver") {
                        TextField("https://.../dns-query", text: $customDoHURL).textInputAutocapitalization(.never)
                        TextField("Bootstrap IPs (e.g. 1.1.1.1)", text: $customDoHBoot).textInputAutocapitalization(.never)
                        Button("Add Custom") {
                            Task { await store.addDoHInstance(resolverURL: customDoHURL, bootstrapDNS: customDoHBoot); customDoHURL = ""; customDoHBoot = ""; showAddDoH = false }
                        }
                        .disabled(customDoHURL.isEmpty || customDoHBoot.isEmpty)
                    }
                }
                .navigationTitle("Add DoH Provider")
                .toolbar { Button("Cancel") { showAddDoH = false } }
            }
        }
    }
}
