import SwiftUI

@main
struct WrtPulseApp: App {
    @StateObject private var store = RouterStore()
    @State private var unlocked = false

    var body: some Scene {
        WindowGroup {
            Group {
                if !store.profile.isConfigured {
                    AddRouterView(isSheet: false)
                } else if store.profile.requireFaceID && !unlocked {
                    VStack(spacing: 18) {
                        Image(systemName: "waveform.path.ecg.rectangle.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(.blue)
                        Text("WrtPulse")
                            .font(.largeTitle.bold())
                        Text("OpenWrt Control Center")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Unlock with Face ID") {
                            Task { unlocked = await KeychainService.authenticateBiometrics() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .task { unlocked = await KeychainService.authenticateBiometrics() }
                } else {
                    TabView {
                        DashboardView()
                            .tabItem { Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent") }
                        DevicesView()
                            .tabItem { Label("Devices", systemImage: "wifi") }
                        SQMView()
                            .tabItem { Label("SQM", systemImage: "speedometer") }
                        DNSAdBlockView()
                            .tabItem { Label("DNS", systemImage: "shield.lefthalf.filled") }
                        ToolsView()
                            .tabItem { Label("Tools", systemImage: "wrench.and.screwdriver") }
                    }
                    .task { await store.connectAndStartPolling() }
                }
            }
            .environmentObject(store)
        }
    }
}
