import SwiftUI

struct AddRouterView: View {
    @Environment(RouterStore.self) private var store
    var isSheet: Bool = false
    @Environment(\.dismiss) private var dismiss

    @State private var routerName = ""
    @State private var lanHost = "192.168.1.1"
    @State private var tailscaleHost = ""
    @State private var username = "root"
    @State private var password = ""
    @State private var useHTTPS = false
    @State private var isConnecting = false
    @State private var localError: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "waveform.path.ecg.rectangle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.blue)
                        Text("Add OpenWrt Router")
                            .font(.title2.bold())
                        Text("Enter your router's LAN IP and optional Tailscale IP. WrtPulse reads all stats natively via /ubus with zero router bloat.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)

                Section("Router Address") {
                    TextField("Nickname (e.g. Home)", text: $routerName)
                    TextField("LAN IP (e.g. 192.168.1.1)", text: $lanHost)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Tailscale IP (optional, 100.x.x.x)", text: $tailscaleHost)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Use HTTPS", isOn: $useHTTPS)
                }

                Section("Login Credentials") {
                    TextField("Username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Root Password", text: $password)
                }

                if let err = localError {
                    Section { Text(err).font(.caption).foregroundStyle(.red) }
                }

                Section {
                    Button { Task { await connectRouter() } } label: {
                        HStack {
                            Spacer()
                            if isConnecting {
                                ProgressView().padding(.trailing, 6)
                                Text("Connecting...")
                            } else {
                                Text("Connect & Save Router").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(isConnecting || (lanHost.trimmingCharacters(in: .whitespaces).isEmpty && tailscaleHost.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
            .navigationTitle(isSheet ? "Add Router" : "Welcome to WrtPulse")
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                }
            }
        }
    }

    private func connectRouter() async {
        isConnecting = true
        localError = nil
        let prof = RouterProfile(
            name: routerName.trimmingCharacters(in: .whitespacesAndNewlines),
            lanHost: lanHost.trimmingCharacters(in: .whitespacesAndNewlines),
            tailscaleHost: tailscaleHost.trimmingCharacters(in: .whitespacesAndNewlines),
            useHTTPS: useHTTPS,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        await store.saveOrAddRouter(prof, password: password)
        isConnecting = false
        if store.route != .disconnected {
            if isSheet { dismiss() }
        } else {
            localError = store.errorMessage ?? "Could not connect. Check IP, Wi-Fi/Tailscale, and password."
        }
    }
}
