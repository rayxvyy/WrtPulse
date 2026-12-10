# WrtPulse — Native SwiftUI Control Center for OpenWrt 25.12

**WrtPulse** is a zero-dependency SwiftUI iOS 17+ app designed specifically for **OpenWrt 25.12.6** (e.g., D-Link DIR-853 A3) over **LAN (`192.168.1.1`)** and **Tailscale (`100.x.x.x`)**.

## Features
- **Zero Router Bloat:** Connects directly to OpenWrt's built-in `/ubus` JSON-RPC API with automatic **LAN → Tailscale** failover and **Face ID + Keychain** security.
- **Live Dashboard:** Real-time WAN Download/Upload Swift Chart, live `1.1.1.1` Ping chart, CPU/RAM/`/overlay` gauges, service pills, quick actions, and 1-tap `.tar.gz` config backup export.
- **Devices & Wi-Fi:** Live per-device data usage chart (KB/s + session MB via kernel `nf_conntrack_acct`), 1-tap device Block/Unblock (`firewall4`), full 2.4 GHz & 5 GHz Wi-Fi editor, **Guest Wi-Fi QR Code**, and **Nearby Channel Scanner**.
- **SQM CAKE:** Live toggle, Download/Upload kbit/s & overhead editor, `tc -s qdisc` telemetry, and 1-tap Cloudflare speed test.
- **DNS & AdBlock-Fast:** Live Queries vs. Blocked chart, Block % & Cache Hit %, Top Blocked Domains with 1-tap Whitelist, 1-tap **Pause AdBlock (10 min)**, and Cloudflare DoH status.
- **Tools:** Native OpenWrt 25.12 **`apk` Package Manager** (with `/overlay` free space display), **Universal UCI Config Editor** with 90-second auto-rollback, Ping/DNS diagnostics, searchable `logread` viewer, and command terminal.

---

## How to Build & Run on iPhone (Mac + Xcode 15+)

### Option A — 1-Command with XcodeGen (Fastest)
```bash
brew install xcodegen
cd WrtPulse
xcodegen generate
open WrtPulse.xcodeproj
```
Select your iPhone as the target, set your Apple Developer Team under **Signing & Capabilities**, and press **Cmd + R**.

### Option B — Manual Xcode Setup (No XcodeGen)
1. Open Xcode → **File → New → Project → iOS App (SwiftUI)** named **`WrtPulse`** (iOS 17.0+).
2. Delete Xcode's template `ContentView.swift` and `WrtPulseApp.swift`.
3. Drag the `WrtPulse/` folder (`App`, `Models`, `Services`, `ViewModels`, `Views`, `Info.plist`, `Assets.xcassets`) into your Xcode project target.
4. Confirm **Build Settings → Info.plist File** points to `WrtPulse/Info.plist`, select your signing team, and build to your iPhone.

---

## Optional One-Time Router Prep (For Live Per-Device Usage & Live AdBlock Charts)
Run once over SSH on your OpenWrt router (uses in-memory counters/logs — zero flash wear):
```sh
grep -q 'nf_conntrack_acct' /etc/sysctl.conf || echo 'net.netfilter.nf_conntrack_acct=1' >> /etc/sysctl.conf
sysctl -p
uci set dhcp.@dnsmasq[0].logqueries='1'
uci commit dhcp
/etc/init.d/dnsmasq restart
```
