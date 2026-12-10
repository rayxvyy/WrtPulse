import SwiftUI

struct ToolsView: View {
    @EnvironmentObject var store: RouterStore
    @State private var pkgSearch = ""
    @State private var newPkgName = ""
    @State private var uciConfigName = "network"
    @State private var diagHost = ""
    @State private var logSearch = ""

    var body: some View {
        NavigationStack {
            List {
                // Native OpenWrt 25.12 Package Manager (/usr/libexec/package-manager-call)
                Section("Package Manager (\(String(format: "%.1f MB", store.metrics.overlayFreeMB)) free)") {
                    HStack {
                        TextField("Package name (e.g. tailscale)", text: $newPkgName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Install") {
                            let pkg = newPkgName
                            newPkgName = ""
                            Task { await store.runPackageAction(action: "install", packageName: pkg) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isLoadingPackages || newPkgName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    Button("Update Package Lists") {
                        Task { await store.runPackageAction(action: "update") }
                    }
                    .disabled(store.isLoadingPackages)

                    if !store.pkgActionOutput.isEmpty {
                        Text(store.pkgActionOutput)
                            .font(.system(.caption2, design: .monospaced))
                    }

                    NavigationLink("Installed Packages (\(store.packages.count))") {
                        List(store.packages.filter { pkgSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(pkgSearch) }) { pkg in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(pkg.name).font(.subheadline.bold())
                                    if !pkg.version.isEmpty {
                                        Text(pkg.version).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button("Remove", role: .destructive) {
                                    Task { await store.runPackageAction(action: "remove", packageName: pkg.name) }
                                }
                                .buttonStyle(.bordered)
                                .font(.caption)
                            }
                        }
                        .navigationTitle("Installed Packages")
                        .searchable(text: $pkgSearch)
                        .task { await store.loadInstalledPackages() }
                    }
                }

                // Native Service Manager (luci.getInitList + setInitAction)
                Section("Router Services") {
                    NavigationLink("Manage Startup Services") {
                        List(store.services) { svc in
                            HStack {
                                Circle().fill(svc.running ? .green : .gray).frame(width: 8, height: 8)
                                VStack(alignment: .leading) {
                                    Text(svc.name).font(.subheadline.bold())
                                    Text(svc.enabled ? "Enabled at boot" : "Disabled").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Restart") {
                                    Task { await store.controlService(svc.name, action: "restart") }
                                }
                                .buttonStyle(.bordered)
                                .font(.caption)
                            }
                        }
                        .navigationTitle("Services")
                        .task { await store.loadServices() }
                    }
                }

                // Universal UCI Config Editor (90s Auto-Rollback)
                Section("Universal UCI Editor (Auto-Rollback)") {
                    Picker("Config", selection: $uciConfigName) {
                        ForEach(["network", "wireless", "firewall", "dhcp", "sqm", "adblock-fast", "https-dns-proxy", "system"], id: \.self) {
                            Text("/etc/config/\($0)").tag($0)
                        }
                    }

                    NavigationLink("Edit /etc/config/\(uciConfigName)") {
                        List(store.uciSections) { sec in
                            Section("\(sec.sectionName) (\(sec.sectionType))") {
                                ForEach(sec.options.keys.sorted(), id: \.self) { key in
                                    UCIOptionRow(
                                        config: uciConfigName,
                                        section: sec.sectionName,
                                        key: key,
                                        initialValue: sec.options[key] ?? ""
                                    )
                                }
                            }
                        }
                        .navigationTitle(uciConfigName)
                        .task { await store.loadUCIConfig(uciConfigName) }
                    }
                }

                // Whitelisted Network Diagnostics (Ping, DNS Lookup, Traceroute)
                Section("Network Diagnostics") {
                    TextField("Host or domain (e.g. google.com)", text: $diagHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    HStack(spacing: 8) {
                        Button("Ping") { Task { await store.runPing(host: diagHost) } }
                        Button("NSLookup") { Task { await store.runNslookup(host: diagHost) } }
                        Button("Traceroute") { Task { await store.runTraceroute(host: diagHost) } }
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isRunningDiag || diagHost.trimmingCharacters(in: .whitespaces).isEmpty)

                    if store.isRunningDiag {
                        ProgressView("Running diagnostic on router...")
                    } else if !store.diagOutput.isEmpty {
                        ScrollView(.horizontal) {
                            Text(store.diagOutput)
                                .font(.system(.caption2, design: .monospaced))
                        }
                    }
                }

                // Whitelisted Kernel Logs (/bin/dmesg -r)
                Section("Logs & Settings") {
                    NavigationLink("Kernel Logs (dmesg)") {
                        ScrollView {
                            let filtered = logSearch.isEmpty
                                ? store.kernelLogs
                                : store.kernelLogs.split(separator: "\n").filter { $0.localizedCaseInsensitiveContains(logSearch) }.joined(separator: "\n")
                            Text(filtered.isEmpty ? "No logs loaded." : filtered)
                                .font(.system(.caption2, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                        .navigationTitle("Kernel Logs")
                        .searchable(text: $logSearch, prompt: "Filter logs...")
                        .toolbar { Button("Refresh") { Task { await store.refreshKernelLogs() } } }
                        .task { await store.refreshKernelLogs() }
                    }

                    NavigationLink("Router, Tailscale & Face ID") {
                        SettingsView()
                    }
                }
            }
            .navigationTitle("Tools")
            .onAppear {
                if diagHost.isEmpty {
                    diagHost = store.metrics.primaryDnsTarget ?? "google.com"
                }
            }
        }
    }
}

struct UCIOptionRow: View {
    @EnvironmentObject var store: RouterStore
    let config: String
    let section: String
    let key: String
    @State var value: String

    init(config: String, section: String, key: String, initialValue: String) {
        self.config = config
        self.section = section
        self.key = key
        _value = State(initialValue: initialValue)
    }

    var body: some View {
        HStack {
            Text(key)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(key, text: $value)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save") {
                Task { await store.saveUCIOption(config: config, section: section, key: key, value: value) }
            }
            .buttonStyle(.bordered)
            .font(.caption2)
        }
    }
}
