# WrtPulse

A lightweight iOS and Android app for monitoring and managing OpenWrt 25.12 routers over your local network or Tailscale.

It talks directly to OpenWrt's built-in `/ubus` API, so you don't need to install any extra background scripts or sniffers on your router.

## Features

- **Overview & Realtime Graphs** — Live WAN/LAN throughput, latency to your router's DNS, CPU/RAM/storage usage, and active TCP/UDP connections.
- **Connected Devices & Wi-Fi** — See connected clients with signal and live speed, rename devices, pin static IPs, block/kick clients, edit Wi-Fi settings, share Wi-Fi QR codes, and scan nearby channels.
- **SQM QoS** — Configure CAKE / fq_codel bandwidth limits, overhead, and per-host fairness, plus a built-in speed test.
- **AdBlock-Fast & DoH** — Manage blocklists, whitelist/blacklist domains, pause/reload AdBlock-Fast, and configure `https-dns-proxy` resolvers.
- **Router Tools** — Package manager (`apk`), firewall port forwarding, DHCP static leases, WAN DNS, startup services, running processes, diagnostics (Ping, NSLookup, Traceroute), logs, and a UCI config editor.
- **Remote Access** — Automatically falls back from LAN (`192.168.1.1`) to your Tailscale IP when you're away from home, with Face ID lock and Keychain storage.
- **Android app** — Native Kotlin and Jetpack Compose version with the same router dashboard, live telemetry, device controls, Wi-Fi tools, SQM, AdBlock/DoH, diagnostics, UCI editor, and router profiles. Android Keystore encrypts saved router passwords; device credentials or biometrics can protect the app.

## Installation

1. Download `WrtPulse.ipa` from the [Releases](../../releases) page.
2. Sideload it to your iPhone using Sideloadly, AltStore, or SideStore.
3. Open the app and enter your router's IP, username (`root`), and password.

### Android

1. Download `app-debug.apk` from the [latest GitHub release](../../releases/latest).
2. Install the APK on an Android 8.0+ device. Android may ask you to allow installs from your browser or file manager.
3. Open WrtPulse and enter your router's LAN address, optional Tailscale address, username, and password.

The release APK is debug-signed for direct installation; it is not intended for Google Play distribution.

## Building from Source

Requires Xcode 15+ (iOS 17+) and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen generate
open WrtPulse.xcodeproj
```

### Building Android

Open the `android/` directory in Android Studio (with Android SDK 35 installed), or build from a machine with Gradle 8.9, Java 17, and the Android SDK configured:

```bash
cd android
gradle assembleDebug
```

This builds the same installable debug APK published on GitHub Releases. Pushes to `main` and version tags run the Android release workflow, which attaches the APK to the matching GitHub release. The workflow can also be manually run to upload a build to an existing release tag.

The Android app uses the system biometric/device-credential prompt when the app lock is enabled.

For router login security, use HTTPS when enabled on the router or connect over a trusted LAN/Tailscale network; OpenWrt's default HTTP ubus endpoint does not encrypt credentials in transit.
