import SwiftUI

struct ToolsView: View {
    @EnvironmentObject var store: RouterStore
    @State private var pkgSearch = ""
    @State private var newPkgName = ""
    @State private var uciConfigName = "network"
    @State private var cmdInput = ""
    @State private var diagHost = "1.1.1.1"
    @State private var logSearch = ""

    var body: some View {
        NavigationStack {
            List {
                // OpenWrt 25.12 Native APK Package Manager
                Section("OpenWrt 25.12 APK Packages (\(store.metrics.overlayFreeKB / 1024) MB free)") {
                    HStack {
                        TextField("Package (e.g. tailscale)", text: $newPkgName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Install") {
                            let name = newPkgName
                            newPkgName = ""
                            Task { await store.runApkAction(install: true, packageName: name) }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    NavigationLink("Installed Packages (\(store.packages.count))") {
                        List(store.packages.filter { pkgSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(pkgSearch) }) { pkg in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(pkg.name).font(.subheadline.bold())
                                    Text(pkg.version).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Remove", role: .destructive) {
                                    Task { await store.runApkAction(install: false, packageName: pkg.name) }
                                }
                                .buttonStyle(.bordered)
                                .font(.caption)
                            }
                        }
                        .navigationTitle("APK Packages")
                        .searchable(text: $pkgSearch)
                        .task { await store.loadInstalledPackages() }
                    }
                }

                // Universal UCI Config Editor (90s Auto-Rollback)
                Section("Universal UCI Editor (Auto-Rollback)") {
                    Picker("Config File", selection: $uciConfigName) {
                        ForEach(["network", "wireless", "firewall", "dhcp", "sqm", "adblock-fast", "https-dns-proxy", "system"], id: \.self) {
                            Text("/etc/config/\($0)").tag($0)
                        }
                    }

                    NavigationLink("Open /etc/config/\(uciConfigName)") {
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

                // Network Diagnostics
                Section("Diagnostics") {
                    HStack {
                        TextField("Host / Domain", text: $diagHost)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Ping") {
                            Task { await store.runDiagnostic(command: "ping -c 4 \(diagHost)") }
                        }
                        .buttonStyle(.bordered)
                        Button("DNS") {
                            Task { await store.runDiagnostic(command: "nslookup \(diagHost) 127.0.0.1") }
                        }
                        .buttonStyle(.bordered)
                    }
                    if !store.diagOutput.isEmpty {
                        Text(store.diagOutput)
                            .font(.system(.caption2, design: .monospaced))
                    }
                }

                // Command Terminal & Live Logs
                Section("Terminal & System Logs") {
                    HStack {
                        TextField("Run router command...", text: $cmdInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Run") {
                            let c = cmdInput
                            cmdInput = ""
                            Task { await store.runTerminalCommand(c) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if !store.terminalOutput.isEmpty {
                        ScrollView {
                            Text(store.terminalOutput)
                                .font(.system(.caption2, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 160)
                    }

                    NavigationLink("Live System Logs (logread)") {
                        ScrollView {
                            let filtered = logSearch.isEmpty
                                ? store.logs
                                : store.logs.split(separator: "\n").filter { $0.localizedCaseInsensitiveContains(logSearch) }.joined(separator: "\n")
                            Text(filtered)
                                .font(.system(.caption2, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                        .navigationTitle("System Logs")
                        .searchable(text: $logSearch, prompt: "Filter logs...")
                        .toolbar { Button("Refresh") { Task { await store.refreshLogs() } } }
                        .task { await store.refreshLogs() }
                    }
                }

                Section("App & Connection") {
                    NavigationLink("Router, Tailscale & Face ID") {
                        SettingsView()
                    }
                }
            }
            .navigationTitle("Tools")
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
