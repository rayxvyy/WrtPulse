# WrtPulse

A lightweight iOS app for monitoring and managing OpenWrt 25.12 routers over your local network or Tailscale.

It talks directly to OpenWrt's built-in `/ubus` API, so you don't need to install any extra background scripts or sniffers on your router.

## Features

- **Overview & Realtime Graphs** — Live WAN/LAN throughput, latency to your router's DNS, CPU/RAM/storage usage, and active TCP/UDP connections.
- **Connected Devices & Wi-Fi** — See connected clients with signal and live speed, rename devices, pin static IPs, block/kick clients, edit Wi-Fi settings, share Wi-Fi QR codes, and scan nearby channels.
- **SQM QoS** — Configure CAKE / fq_codel bandwidth limits, overhead, and per-host fairness, plus a built-in speed test.
- **AdBlock-Fast & DoH** — Manage blocklists, whitelist/blacklist domains, pause/reload AdBlock-Fast, and configure `https-dns-proxy` resolvers.
- **Router Tools** — Package manager (`apk`), firewall port forwarding, DHCP static leases, WAN DNS, startup services, running processes, diagnostics (Ping, NSLookup, Traceroute), logs, and a UCI config editor.
- **Remote Access** — Automatically falls back from LAN (`192.168.1.1`) to your Tailscale IP when you're away from home, with Face ID lock and Keychain storage.

## Installation

1. Download `WrtPulse.ipa` from the [Releases](../../releases) page.
2. Sideload it to your iPhone using Sideloadly, AltStore, or SideStore.
3. Open the app and enter your router's IP, username (`root`), and password.

## Building from Source

Requires Xcode 15+ (iOS 17+) and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen generate
open WrtPulse.xcodeproj
```
