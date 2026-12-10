import SwiftUI

struct AddRouterView: View {
    @EnvironmentObject var store: RouterStore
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
                        Text("Add Your OpenWrt Router")
                            .font(.title2.bold())
                        Text("Enter your router's LAN IP (and optional Tailscale IP for remote access). All data is read live from your router.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)

                Section("Router Address") {
                    TextField("Nickname (optional, e.g. Home Router)", text: $routerName)
                    TextField("LAN IP (e.g. 192.168.1.1)", text: $lanHost)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Tailscale IP (optional, 100.x.x.x)", text: $tailscaleHost)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Use HTTPS", isOn: $useHTTPS)
                }

                Section("Login Credentials") {
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Root Password", text: $password)
                }

                if let err = localError {
                    Section {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await connectRouter() }
                    } label: {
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
            .navigationTitle(isSheet ? "Edit Router" : "Welcome to WrtPulse")
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
            .onAppear {
                if store.profile.isConfigured {
                    routerName = store.profile.name
                    lanHost = store.profile.lanHost
                    tailscaleHost = store.profile.tailscaleHost
                    username = store.profile.username
                    password = store.password
                    useHTTPS = store.profile.useHTTPS
                }
            }
        }
    }

    private func connectRouter() async {
        isConnecting = true
        localError = nil
        var newProfile = store.profile
        newProfile.name = routerName.trimmingCharacters(in: .whitespacesAndNewlines)
        newProfile.lanHost = lanHost.trimmingCharacters(in: .whitespacesAndNewlines)
        newProfile.tailscaleHost = tailscaleHost.trimmingCharacters(in: .whitespacesAndNewlines)
        newProfile.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        newProfile.useHTTPS = useHTTPS

        await store.saveCredentialsAndConnect(profile: newProfile, password: password)
        isConnecting = false

        if store.route != .disconnected {
            if isSheet { dismiss() }
        } else {
            localError = store.errorMessage ?? "Could not reach router. Check IP, Wi-Fi/Tailscale, and password."
        }
    }
}
