import SwiftUI

struct SettingsView: View {
    @Environment(RouterStore.self) private var store
    @State private var showRouterSwitcher = false
    @State private var confirmReboot = false

    var body: some View {
        NavigationStack {
            List {
                Section("General") {
                    Toggle("Auto Refresh", isOn: Binding(
                        get: { store.activeProfile.autoRefresh },
                        set: { val in store.updateActiveProfileSettings { $0.autoRefresh = val } }
                    ))

                    Picker("Refresh Interval", selection: Binding(
                        get: { Int(store.activeProfile.pollingIntervalSeconds) },
                        set: { val in store.updateActiveProfileSettings { $0.pollingIntervalSeconds = Double(val) } }
                    )) {
                        Text("2s").tag(2)
                        Text("3s").tag(3)
                        Text("5s").tag(5)
                        Text("10s").tag(10)
                    }

                    Picker("Appearance", selection: Binding(
                        get: { store.activeProfile.appearance },
                        set: { val in store.updateActiveProfileSettings { $0.appearance = val } }
                    )) {
                        Text("Dark (OLED)").tag("dark")
                        Text("Follow System").tag("system")
                        Text("Light").tag("light")
                    }

                    Toggle("Face ID Lock", isOn: Binding(
                        get: { store.activeProfile.requireFaceID },
                        set: { val in store.updateActiveProfileSettings { $0.requireFaceID = val } }
                    ))
                }

                Section("Current Router") {
                    LabeledContent("Name", value: store.activeProfile.displayName)
                    LabeledContent("LAN Host", value: store.activeProfile.lanHost.isEmpty ? "—" : store.activeProfile.lanHost)
                    LabeledContent("Tailscale Host", value: store.activeProfile.tailscaleHost.isEmpty ? "Not set" : store.activeProfile.tailscaleHost)
                    LabeledContent("Route", value: store.route.rawValue)

                    Button("Switch / Manage Routers (\(store.profiles.count))") {
                        showRouterSwitcher = true
                    }
                }

                Section("Actions") {
                    Button("Reboot Router", role: .destructive) {
                        confirmReboot = true
                    }
                }
            }
            .contentMargins(.bottom, 124, for: .scrollContent)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showRouterSwitcher) { RouterSwitcherSheet() }
            .alert("Reboot Router?", isPresented: $confirmReboot) {
                Button("Cancel", role: .cancel) {}
                Button("Reboot", role: .destructive) { Task { await store.rebootRouter() } }
            }
        }
    }
}

struct RouterSwitcherSheet: View {
    @Environment(RouterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showAddNew = false

    var body: some View {
        NavigationStack {
            List {
                Section("Saved Routers") {
                    ForEach(store.profiles) { prof in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(prof.displayName).font(.headline)
                                Text("\(prof.lanHost)\(prof.tailscaleHost.isEmpty ? "" : " • \(prof.tailscaleHost)")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if prof.id == store.activeProfileId {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Task { await store.switchToRouter(prof); dismiss() }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                Task { await store.deleteRouter(prof) }
                            }
                        }
                    }
                }
                Section {
                    Button { showAddNew = true } label: {
                        Label("Add Another Router", systemImage: "plus.circle.fill")
                    }
                }
            }
            .navigationTitle("All Routers")
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $showAddNew) { AddRouterView(isSheet: true) }
        }
    }
}
