# WrtPulse

**WrtPulse** is a native, zero-dependency **SwiftUI iOS 17+** control center for **OpenWrt 25.12** routers—built directly on OpenWrt's native `/ubus` JSON-RPC API with **zero extra router daemons or DPI sniffers**.

## Major Features

- **Liquid Glass Floating UI & 120fps Engine:** Built with SwiftUI `@Observable` + parallel `async let` polling and a floating Liquid Glass pill tab bar that shrinks cleanly while scrolling.
- **Auto LAN → Tailscale Remote Access:** Seamlessly connects over local LAN (`192.168.1.1`) at home and switches to your router's Tailscale IP (`100.x.x.x`) when away, protected by **Face ID** and **iOS Keychain**.
- **Overview Dashboard:** 2×3 tinted stat grid (CPU, Memory, Connections, Online Devices, Live Speed, and dynamic Latency to your router's configured DNS), At a Glance WAN IP/uptime, collapsible System Info, Network Ports, Wi-Fi, Storage (`/overlay` & `/tmp`), and Quick Actions.
- **Realtime Telemetry:**
  - **Traffic:** Per-interface live charts (`ifb4wan`, `wan`, `br-lan`, `eth0`), `1m / 5m / 15m` windows, Top Devices Right Now, and total traffic since boot.
  - **Connections:** Live TCP / UDP / Other chart and Top 10 active flows by traffic (`conntrack`).
  - **System:** Live CPU/Memory % and 1m/5m/15m Load charts with core-limit indicator.
- **Connected Devices & Wi-Fi:** Sort by Speed/Connections, filter Online/Offline, MAC vendor detection, and full per-device controls (**Speed History graph**, Rename, Pin Static IP, Time Control curfew, Block Site, Port Forwarding, Kick Wi-Fi client, Block/Unblock), plus Wi-Fi Editor, **Guest Wi-Fi + QR Code**, and **Channel Analyzer**.
- **SQM CAKE QoS:** Full bandwidth, queue discipline (`cake` / `fq_codel`), script, ECN, overhead presets, per-host fairness (`nat dual-dsthost`/`dual-srchost`), and built-in Cloudflare Speed Test.
- **AdBlock-Fast & DNS-over-HTTPS (DoH):** Toggle/add/remove blocklists, manage Allowed & Blocked domains, Force DNS, Pause/Reload, and add/delete DoH resolvers (Cloudflare, Quad9, AdGuard, Google, or custom).
- **Full Router Tools:** Native OpenWrt 25.12 **`apk` Package Manager**, DHCP Static Leases, WAN DNS Editor, Firewall & Port Forwarding, **8-Point Network Health Check**, Startup Services, Running Processes, Hardware LEDs, Ping/NSLookup/Traceroute Diagnostics, Kernel Logs, Universal UCI Editor (with 90s auto-rollback), and Multi-Router Switcher.

---

## Install on iPhone (No Mac Required)
1. Download **`WrtPulse.ipa`** from the [Releases](../../releases) page.
2. Sideload onto your iPhone using **Sideloadly**, **AltStore**, or **SideStore**.
3. Open **WrtPulse** and enter your router's LAN IP (and optional Tailscale IP), username (`root`), and password.

## Build From Source (Xcode 15+ / iOS 17+)
```bash
brew install xcodegen
xcodegen generate
open WrtPulse.xcodeproj
```
