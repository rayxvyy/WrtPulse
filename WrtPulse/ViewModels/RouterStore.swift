import Foundation
import SwiftUI

@MainActor
final class RouterStore: ObservableObject {
    @Published var profile: RouterProfile
    @Published var password: String
    @Published var route: ConnectionRoute = .disconnected
    @Published var errorMessage: String? = nil
    @Published var statusBanner: String? = nil

    @Published var metrics = SystemMetrics()
    @Published var trafficHistory: [TrafficPoint] = []
    @Published var devices: [ClientDevice] = []
    @Published var wifi2G = WiFiConfig(radioSection: "radio0", ifaceSection: "default_radio0", bandLabel: "2.4 GHz")
    @Published var wifi5G = WiFiConfig(radioSection: "radio1", ifaceSection: "default_radio1", bandLabel: "5 GHz")
    @Published var scanResults: [WiFiScanEntry] = []
    @Published var isScanningWiFi = false

    @Published var sqmConfig = SQMConfig()
    @Published var sqmStats = SQMStats()
    @Published var speedTestResult: String = ""
    @Published var isTestingSpeed = false

    @Published var dnsState = AdBlockDoHState()
    @Published var dnsHistory: [DNSStatPoint] = []

    @Published var packages: [ApkPackage] = []
    @Published var uciSections: [UCISectionItem] = []
    @Published var logs: String = ""
    @Published var terminalOutput: String = ""
    @Published var diagOutput: String = ""
    @Published var backupFileURL: URL? = nil

    private var client: UbusClient
    private var pollTask: Task<Void, Never>?
    private var lastWanRx: Int64 = 0
    private var lastWanTx: Int64 = 0
    private var lastPollTime: Date?
    private var lastDeviceBytes: [String: (rx: Int64, tx: Int64)] = [:]

    init() {
        let savedProfile = KeychainService.loadProfile()
        let savedPassword = KeychainService.loadPassword()
        self.profile = savedProfile
        self.password = savedPassword
        self.client = UbusClient(profile: savedProfile, password: savedPassword)
    }

    func saveCredentialsAndConnect(profile: RouterProfile, password: String) async {
        self.profile = profile
        self.password = password
        KeychainService.saveProfile(profile)
        KeychainService.savePassword(password)
        await client.updateCredentials(profile: profile, password: password)
        await connectAndStartPolling()
    }

    func disconnectAndClearRouter() async {
        stopPolling()
        let empty = RouterProfile()
        self.profile = empty
        self.password = ""
        self.route = .disconnected
        self.metrics = SystemMetrics()
        self.trafficHistory = []
        self.devices = []
        self.dnsHistory = []
        self.errorMessage = nil
        self.statusBanner = nil
        KeychainService.saveProfile(empty)
        KeychainService.savePassword("")
        await client.updateCredentials(profile: empty, password: "")
    }

    func connectAndStartPolling() async {
        errorMessage = nil
        do {
            route = try await client.connect()
            await loadBoardInfo()
            await refreshAllStaticConfigs()
            startPolling()
        } catch {
            route = .disconnected
            errorMessage = error.localizedDescription
        }
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollLiveTelemetry()
                let delayNs = UInt64(max(2.0, self.profile.pollingIntervalSeconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: delayNs)
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - Board & Live Telemetry

    private func loadBoardInfo() async {
        guard let board = try? await client.call(object: "system", method: "board") else { return }
        metrics.hostname = board["hostname"] as? String ?? metrics.hostname
        metrics.model = board["model"] as? String ?? metrics.model
        if let release = board["release"] as? [String: Any],
           let ver = release["version"] as? String {
            metrics.openwrtVersion = ver
        }
    }

    func pollLiveTelemetry() async {
        do {
            let sys = try await client.call(object: "system", method: "info")
            metrics.uptimeSeconds = sys["uptime"] as? Int ?? metrics.uptimeSeconds
            if let loads = sys["load"] as? [Int] {
                if loads.count > 0 { metrics.load1m = Double(loads[0]) / 65536.0 }
                if loads.count > 1 { metrics.load5m = Double(loads[1]) / 65536.0 }
                if loads.count > 2 { metrics.load15m = Double(loads[2]) / 65536.0 }
            }
            if let mem = sys["memory"] as? [String: Any] {
                metrics.memTotalBytes = Int64(mem["total"] as? Int ?? 1)
                metrics.memAvailableBytes = Int64(mem["available"] as? Int ?? 0)
            }

            let raw = try await client.execShell("""
                df -k /overlay | tail -n 1;
                echo '---WAN---';
                grep '^ *wan:' /proc/net/dev;
                echo '---PING---';
                ping -c 1 -W 1 1.1.1.1 2>/dev/null | grep 'time=';
                echo '---CONNTRACK---';
                cat /proc/net/nf_conntrack 2>/dev/null | grep 'bytes=' | head -n 400;
                echo '---LEASES---';
                cat /tmp/dhcp.leases 2>/dev/null;
                echo '---DNSLOG---';
                logread | grep 'dnsmasq' | tail -n 150
                """)
            parseLiveBundle(raw)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func parseLiveBundle(_ raw: String) {
        let now = Date()
        let lines = raw.components(separatedBy: "\n")

        // 1. Overlay space
        if let first = lines.first {
            let cols = first.split(separator: " ").map(String.init)
            if cols.count >= 4 {
                metrics.overlayTotalKB = Int64(cols[1]) ?? 1
                metrics.overlayUsedKB = Int64(cols[2]) ?? 0
                metrics.overlayFreeKB = Int64(cols[3]) ?? 0
            }
        }

        // 2. WAN Speed & Ping
        var dlMbps = 0.0
        var ulMbps = 0.0
        var pingMs = 0.0
        if let wanLine = lines.first(where: { $0.contains("wan:") }) {
            let parts = wanLine
                .replacingOccurrences(of: "wan:", with: "")
                .split(separator: " ")
                .compactMap { Int64($0) }
            if parts.count >= 9 {
                let rx = parts[0]
                let tx = parts[8]
                if let prev = lastPollTime, rx >= lastWanRx, tx >= lastWanTx {
                    let dt = max(0.5, now.timeIntervalSince(prev))
                    dlMbps = Double(rx - lastWanRx) * 8.0 / dt / 1_000_000.0
                    ulMbps = Double(tx - lastWanTx) * 8.0 / dt / 1_000_000.0
                }
                lastWanRx = rx
                lastWanTx = tx
            }
        }
        if let pingLine = lines.first(where: { $0.contains("time=") }),
           let range = pingLine.range(of: "time=") {
            let tail = pingLine[range.upperBound...].split(separator: " ").first ?? ""
            pingMs = Double(tail) ?? 0
            dnsState.dohLatencyMs = pingMs
        }
        lastPollTime = now
        trafficHistory.append(TrafficPoint(timestamp: now, downloadMbps: dlMbps, uploadMbps: ulMbps, pingMs: pingMs))
        if trafficHistory.count > 30 { trafficHistory.removeFirst() }

        // 3. Per-Device Live Data Usage (nf_conntrack + dhcp.leases)
        var ipUsage: [String: (rx: Int64, tx: Int64)] = [:]
        for line in lines where line.contains("src=192.168.") && line.contains("bytes=") {
            let tokens = line.split(separator: " ")
            guard let src = tokens.first(where: { $0.hasPrefix("src=192.168.") })?.dropFirst(4) else { continue }
            let byteTokens = tokens.filter { $0.hasPrefix("bytes=") }.compactMap { Int64($0.dropFirst(6)) }
            let tx = byteTokens.first ?? 0
            let rx = byteTokens.count > 1 ? byteTokens[1] : 0
            let key = String(src)
            let cur = ipUsage[key] ?? (0, 0)
            ipUsage[key] = (cur.rx + rx, cur.tx + tx)
        }

        var updatedDevices: [ClientDevice] = []
        for line in lines {
            let cols = line.split(separator: " ").map(String.init)
            if cols.count >= 4, cols[2].hasPrefix("192.168.") {
                let mac = cols[1].lowercased()
                let ip = cols[2]
                let name = cols[3] == "*" ? ip : cols[3]
                let cur = ipUsage[ip] ?? (0, 0)
                let prev = lastDeviceBytes[ip] ?? cur
                let dt = max(1.0, profile.pollingIntervalSeconds)
                let rxRate = max(0, Double(cur.rx - prev.rx) / dt)
                let txRate = max(0, Double(cur.tx - prev.tx) / dt)
                lastDeviceBytes[ip] = cur

                let existing = devices.first(where: { $0.mac == mac })
                updatedDevices.append(ClientDevice(
                    name: name,
                    ip: ip,
                    mac: mac,
                    band: existing?.band ?? "Wi-Fi / LAN",
                    signalDbm: existing?.signalDbm,
                    bitrateMbps: existing?.bitrateMbps,
                    rxBytesPerSec: rxRate,
                    txBytesPerSec: txRate,
                    totalSessionBytes: cur.rx + cur.tx,
                    isBlocked: existing?.isBlocked ?? false
                ))
            }
        }
        if !updatedDevices.isEmpty {
            devices = updatedDevices.sorted { $0.downloadKbps > $1.downloadKbps }
        }

        // 4. Live DNS & AdBlock-Fast Stats
        var qCount = 0
        var bCount = 0
        var cCount = 0
        var blockedMap: [String: Int] = [:]
        for line in lines where line.contains("dnsmasq[") {
            if line.contains("query[") { qCount += 1 }
            if line.contains("cached ") { cCount += 1 }
            if line.contains("config ") && line.contains(" is NXDOMAIN") {
                bCount += 1
                if let r = line.range(of: "config ") {
                    let dom = String(line[r.upperBound...].split(separator: " ").first ?? "")
                    if !dom.isEmpty { blockedMap[dom, default: 0] += 1 }
                }
            }
        }
        dnsState.totalRecentQueries = qCount
        dnsState.totalRecentBlocked = bCount
        dnsState.cacheHitQueries = cCount
        dnsState.topBlockedDomains = blockedMap
            .map { DomainCount(domain: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
            .prefix(12)
            .map { $0 }
        dnsHistory.append(DNSStatPoint(timestamp: now, totalQueries: qCount, blockedQueries: bCount))
        if dnsHistory.count > 20 { dnsHistory.removeFirst() }
    }

    // MARK: - Config Loaders & Actions

    func refreshAllStaticConfigs() async {
        await loadSQM()
        await loadWiFi()
        await loadAdBlockDoH()
    }

    func loadSQM() async {
        guard let values = try? await client.uciGet(config: "sqm"),
              let eth = values["eth1"] as? [String: Any] else { return }
        sqmConfig.enabled = (eth["enabled"] as? String) == "1"
        sqmConfig.downloadKbps = Int(eth["download"] as? String ?? "18000") ?? 18000
        sqmConfig.uploadKbps = Int(eth["upload"] as? String ?? "18000") ?? 18000
        sqmConfig.overhead = Int(eth["overhead"] as? String ?? "44") ?? 44
        sqmConfig.iqdiscOpts = eth["iqdisc_opts"] as? String ?? "nat dual-dsthost"
        sqmConfig.eqdiscOpts = eth["eqdisc_opts"] as? String ?? "nat dual-srchost"
        if let tcOut = try? await client.execShell("tc -s qdisc show dev ifb4wan; echo '---'; tc -s qdisc show dev wan") {
            sqmStats.rawOutput = tcOut
        }
    }

    func saveSQM() async {
        do {
            try await client.uciSet(config: "sqm", section: sqmConfig.section, values: [
                "enabled": sqmConfig.enabled ? "1" : "0",
                "download": String(sqmConfig.downloadKbps),
                "upload": String(sqmConfig.uploadKbps),
                "overhead": String(sqmConfig.overhead),
                "iqdisc_opts": sqmConfig.iqdiscOpts,
                "eqdisc_opts": sqmConfig.eqdiscOpts
            ])
            try await client.uciCommit(config: "sqm")
            _ = try await client.execShell("/etc/init.d/sqm restart")
            statusBanner = "SQM CAKE saved & restarted"
            await loadSQM()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func runSpeedTest() async {
        isTestingSpeed = true
        defer { isTestingSpeed = false }
        let out = try? await client.execShell("""
            echo -n 'DL: '; curl -o /dev/null -s -m 12 -w '%{speed_download}\n' 'https://speed.cloudflare.com/__down?bytes=8000000';
            echo -n 'UL: '; dd if=/dev/zero bs=1M count=4 2>/dev/null | curl -s -m 12 -X POST --data-binary @- -o /dev/null -w '%{speed_upload}\n' 'https://speed.cloudflare.com/__up'
            """)
        let lines = (out ?? "").split(separator: "\n")
        let dlB = Double(lines.first(where: { $0.hasPrefix("DL:") })?.dropFirst(4).trimmingCharacters(in: .whitespaces) ?? "0") ?? 0
        let ulB = Double(lines.first(where: { $0.hasPrefix("UL:") })?.dropFirst(4).trimmingCharacters(in: .whitespaces) ?? "0") ?? 0
        speedTestResult = String(format: "Down: %.1f Mbps  •  Up: %.1f Mbps", dlB * 8 / 1_000_000, ulB * 8 / 1_000_000)
    }

    func loadWiFi() async {
        guard let values = try? await client.uciGet(config: "wireless") else { return }
        func mapBand(_ rKey: String, _ iKey: String, _ label: String) -> WiFiConfig {
            let r = values[rKey] as? [String: Any] ?? [:]
            let i = values[iKey] as? [String: Any] ?? [:]
            return WiFiConfig(
                radioSection: rKey,
                ifaceSection: iKey,
                bandLabel: label,
                ssid: i["ssid"] as? String ?? "",
                key: i["key"] as? String ?? "",
                channel: r["channel"] as? String ?? "auto",
                htmode: r["htmode"] as? String ?? "HT20",
                encryption: i["encryption"] as? String ?? "psk2",
                country: r["country"] as? String ?? "US",
                wmm: (i["wmm"] as? String ?? "1") == "1",
                disassocLowAck: (i["disassoc_low_ack"] as? String ?? "0") == "1"
            )
        }
        wifi2G = mapBand("radio0", "default_radio0", "2.4 GHz")
        wifi5G = mapBand("radio1", "default_radio1", "5 GHz")
    }

    func saveWiFi(_ cfg: WiFiConfig) async {
        do {
            try await client.uciSet(config: "wireless", section: cfg.radioSection, values: [
                "channel": cfg.channel,
                "htmode": cfg.htmode,
                "country": cfg.country
            ])
            try await client.uciSet(config: "wireless", section: cfg.ifaceSection, values: [
                "ssid": cfg.ssid,
                "key": cfg.key,
                "encryption": cfg.encryption,
                "wmm": cfg.wmm ? "1" : "0",
                "disassoc_low_ack": cfg.disassocLowAck ? "1" : "0"
            ])
            try await client.uciCommit(config: "wireless")
            _ = try await client.execShell("wifi reload")
            statusBanner = "\(cfg.bandLabel) Wi-Fi saved & reloading"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func scanWiFiChannels() async {
        isScanningWiFi = true
        defer { isScanningWiFi = false }
        let out = (try? await client.execShell("iwinfo phy0-ap0 scan 2>/dev/null; echo '===5G==='; iwinfo phy1-ap0 scan 2>/dev/null")) ?? ""
        var entries: [WiFiScanEntry] = []
        var currentBand = "2.4 GHz"
        var curSSID = "Hidden"
        var curCh = 0

        for rawLine in out.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line == "===5G===" { currentBand = "5 GHz"; continue }
            if line.hasPrefix("ESSID:") {
                curSSID = line.replacingOccurrences(of: "ESSID:", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                if curSSID.isEmpty || curSSID == "unknown" { curSSID = "Hidden" }
            } else if line.contains("Channel:") {
                if let r = line.range(of: "Channel:") {
                    curCh = Int(line[r.upperBound...].trimmingCharacters(in: .whitespaces).split(separator: " ").first ?? "") ?? 0
                }
            } else if line.hasPrefix("Signal:") {
                let sig = Int(line.replacingOccurrences(of: "Signal:", with: "").trimmingCharacters(in: .whitespaces).split(separator: " ").first ?? "") ?? -99
                if curCh > 0 {
                    entries.append(WiFiScanEntry(ssid: curSSID, channel: curCh, signalDbm: sig, band: currentBand))
                }
            }
        }
        scanResults = entries.sorted { $0.signalDbm > $1.signalDbm }
    }

    func toggleBlockDevice(_ device: ClientDevice) async {
        let ruleName = "Block_\(device.mac.replacingOccurrences(of: ":", with: ""))"
        let cmd = device.isBlocked
            ? "for s in $(uci show firewall | grep \"name='\(ruleName)'\" | cut -d. -f2); do uci delete firewall.$s; done; uci commit firewall; /etc/init.d/firewall restart"
            : "uci add firewall rule; uci set firewall.@rule[-1].name='\(ruleName)'; uci set firewall.@rule[-1].src='lan'; uci set firewall.@rule[-1].dest='wan'; uci set firewall.@rule[-1].src_mac='\(device.mac)'; uci set firewall.@rule[-1].target='REJECT'; uci commit firewall; /etc/init.d/firewall restart"
        _ = try? await client.execShell(cmd)
        if let idx = devices.firstIndex(where: { $0.id == device.id }) {
            devices[idx].isBlocked.toggle()
        }
    }

    func loadAdBlockDoH() async {
        if let status = try? await client.execShell("/etc/init.d/adblock-fast status; echo '---'; /etc/init.d/https-dns-proxy status") {
            dnsState.adblockEnabled = status.contains("blocking")
            dnsState.dohRunning = status.contains("running")
            if let num = status.split(separator: " ").compactMap({ Int($0) }).first(where: { $0 > 100 }) {
                dnsState.blockedDomainCount = num
            }
        }
    }

    func toggleAdBlock(enable: Bool) async {
        let cmd = enable
            ? "uci set adblock-fast.config.enabled='1'; uci commit adblock-fast; /etc/init.d/adblock-fast start"
            : "uci set adblock-fast.config.enabled='0'; uci commit adblock-fast; /etc/init.d/adblock-fast stop"
        _ = try? await client.execShell(cmd)
        dnsState.adblockEnabled = enable
        statusBanner = enable ? "AdBlock-Fast enabled" : "AdBlock-Fast disabled"
    }

    func pauseAdBlock10Min() async {
        _ = try? await client.execShell("/etc/init.d/adblock-fast pause 600")
        dnsState.pausedUntil = Date().addingTimeInterval(600)
        statusBanner = "AdBlock-Fast paused for 10 minutes"
    }

    func whitelistDomain(_ domain: String) async {
        let clean = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        _ = try? await client.execShell("uci add_list adblock-fast.config.allowed_domain='\(clean)'; uci commit adblock-fast; /etc/init.d/adblock-fast reload")
        statusBanner = "Whitelisted \(clean)"
    }

    // MARK: - OpenWrt 25.12 APK Packages, UCI Editor, Backup, Diagnostics

    func loadInstalledPackages() async {
        guard let out = try? await client.execShell("apk list -I") else { return }
        packages = out.split(separator: "\n").compactMap { line in
            let first = line.split(separator: " ").first.map(String.init) ?? ""
            guard !first.isEmpty else { return nil }
            let comps = first.split(separator: "-")
            let name = comps.dropLast(2).joined(separator: "-")
            return ApkPackage(name: name.isEmpty ? first : name, version: first, installed: true)
        }.sorted { $0.name < $1.name }
    }

    func runApkAction(install: Bool, packageName: String) async {
        let clean = packageName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let action = install ? "apk update && apk add" : "apk del"
        let out = (try? await client.execShell("\(action) \(clean)")) ?? ""
        terminalOutput = out
        statusBanner = install ? "Installed \(clean)" : "Removed \(clean)"
        await loadInstalledPackages()
    }

    func loadUCIConfig(_ configName: String) async {
        guard let dict = try? await client.uciGet(config: configName) else { return }
        uciSections = dict.compactMap { (secName, val) -> UCISectionItem? in
            guard let map = val as? [String: Any] else { return nil }
            let secType = map[".type"] as? String ?? "section"
            var opts: [String: String] = [:]
            for (k, v) in map where !k.hasPrefix(".") {
                opts[k] = "\(v)"
            }
            return UCISectionItem(packageName: configName, sectionName: secName, sectionType: secType, options: opts)
        }.sorted { $0.sectionName < $1.sectionName }
    }

    func saveUCIOption(config: String, section: String, key: String, value: String) async {
        do {
            try await client.uciSet(config: config, section: section, values: [key: value])
            try await client.uciApplyWithRollback()
            statusBanner = "Saved \(config).\(section).\(key)"
            await loadUCIConfig(config)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportConfigBackup() async {
        guard let b64 = try? await client.execShell("sysupgrade -b - 2>/dev/null | base64"),
              let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else {
            errorMessage = "Could not generate config backup."
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("openwrt-backup-\(Int(Date().timeIntervalSince1970)).tar.gz")
        do {
            try data.write(to: url)
            backupFileURL = url
            statusBanner = "Backup ready to share"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func runDiagnostic(command: String) async {
        diagOutput = (try? await client.execShell(command)) ?? "No output"
    }

    func quickAction(_ shell: String, label: String) async {
        _ = try? await client.execShell(shell)
        statusBanner = label
    }

    func refreshLogs() async {
        logs = (try? await client.execShell("logread | tail -n 120")) ?? ""
    }

    func runTerminalCommand(_ cmd: String) async {
        let clean = cmd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let out = (try? await client.execShell(clean)) ?? ""
        terminalOutput += "\n$ \(clean)\n\(out)\n"
    }
}
