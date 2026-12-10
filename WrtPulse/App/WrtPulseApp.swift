import SwiftUI

@main
struct WrtPulseApp: App {
    @State private var store = RouterStore()
    @State private var unlocked = false
    @State private var isTabBarCompact = false

    private var preferredScheme: ColorScheme? {
        switch store.activeProfile.appearance {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if !store.hasConfiguredRouter {
                    AddRouterView(isSheet: false)
                } else if store.activeProfile.requireFaceID && !unlocked {
                    VStack(spacing: 18) {
                        Image(systemName: "waveform.path.ecg.rectangle.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(.blue)
                        Text("WrtPulse").font(.largeTitle.bold())
                        Text("OpenWrt Control Center").font(.subheadline).foregroundStyle(.secondary)
                        Button("Unlock with Face ID") {
                            Task { unlocked = await KeychainService.authenticateBiometrics() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .task { unlocked = await KeychainService.authenticateBiometrics() }
                } else {
                    ZStack(alignment: .bottom) {
                        Group {
                            switch store.selectedTab {
                            case .overview: DashboardView()
                            case .realtime: RealtimeView()
                            case .devices: DevicesView()
                            case .services: ToolsView()
                            case .settings: SettingsView()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .trackLiquidBarShrink(isCompact: $isTabBarCompact)

                        LiquidGlassTabBar(selectedTab: $store.selectedTab, isCompact: $isTabBarCompact)
                    }
                    .ignoresSafeArea(.keyboard, edges: .bottom)
                    .task { await store.connectAndStartPolling() }
                    .onChange(of: store.selectedTab) { _, _ in
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            isTabBarCompact = false
                        }
                    }
                }
            }
            .environment(store)
            .preferredColorScheme(preferredScheme)
        }
    }
}
