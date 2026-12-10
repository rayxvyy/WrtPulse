import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: RouterStore
    @State private var draftProfile = RouterProfile()
    @State private var draftPassword = ""

    var body: some View {
        Form {
            Section("Router Connection (Auto LAN → Tailscale)") {
                TextField("Router Name", text: $draftProfile.name)
                TextField("LAN Host (e.g. 192.168.1.1)", text: $draftProfile.lanHost)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Tailscale IP (e.g. 100.x.x.x)", text: $draftProfile.tailscaleHost)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Toggle("Use HTTPS", isOn: $draftProfile.useHTTPS)
            }

            Section("Credentials (Stored in iOS Keychain)") {
                TextField("Username", text: $draftProfile.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Root Password", text: $draftPassword)
                Toggle("Require Face ID to Unlock", isOn: $draftProfile.requireFaceID)
            }

            Section("Live Polling") {
                Stepper(
                    "Refresh every \(Int(draftProfile.pollingIntervalSeconds))s",
                    value: $draftProfile.pollingIntervalSeconds,
                    in: 2...15,
                    step: 1
                )
            }

            Button("Save & Reconnect") {
                Task {
                    await store.saveCredentialsAndConnect(profile: draftProfile, password: draftPassword)
                }
            }
            .buttonStyle(.borderedProminent)

            Section {
                Button("Remove Router & Reset", role: .destructive) {
                    Task { await store.disconnectAndClearRouter() }
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            draftProfile = store.profile
            draftPassword = store.password
        }
    }
}
