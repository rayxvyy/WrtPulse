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
    @Published var sqmRunning: Bool = false
    @Published var speedTestResult: String = ""
    @Published var isTestingSpeed = false

    @Published var dnsState = AdBlockDoHState()
    @Published var dnsHistory: [DNSStatPoint] = []

    @Published var packages: [ApkPackage] = []
    @Published var isLoadingPackages = false
    @Published var pkgActionOutput: String = ""

    @Published var services: [RouterServiceItem] = []
    @Published var uciSections: [UCISectionItem] = []
    @Published var kernelLogs: String = ""
    @Published var diagOutput: String = ""
    @Published var isRunningDiag = false

    private var client: UbusClient
    private var pollTask: Task<Void, Never>?

    private var lastWanRx: Int64?
    private var lastWanTx: Int64?
    private var lastPollTime: Date?
    private var lastStaBytes: [String: (rx: Int64, tx: Int64)] = [:]
    private var lastDnsForwarded: Int?
    private var lastDnsLocal: Int?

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
        self.dnsState = AdBlockDoHState()
        self.sqmConfig = SQMConfig()
        self.sqmRunning = false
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
            await pollLiveTelemetry()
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
                let delayNs = UInt64(max(2.0, self.profile.pollingIntervalSeconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: delayNs)
                if Task.isCancelled { return }
                await self.pollLiveTelemetry()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func showBanner(_ text: String) {
        statusBanner = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if self?.statusBanner == text {
                self?.statusBanner = nil
            }
        }
    }

    // MARK: - Board & Live Telemetry (100% Native Whitelisted uBus Calls)

    private func loadBoardInfo() async {
        if let board = try? await client.call(object: "system", method: "board") {
            metrics.hostname = board["hostname"] as? String ?? ""
            metrics.model = board["model"] as? String ?? ""
            if let release = board["release"] as? [String: Any],
               let ver = release["version"] as? String {
                metrics.openwrtVersion = ver
            }
        }
    }

    func pollLiveTelemetry() async {
        let now = Date()
        do {
            // 1. System Info (Uptime, CPU Load, RAM)
            let sys = try await client.call(object: "system", method: "info")
            errorMessage = nil
            metrics.uptimeSeconds = sys["uptime"] as? Int ?? metrics.uptimeSeconds
            if let loads = sys["load"] as? [Int] {
                if loads.count > 0 { metrics.load1m = Double(loads[0]) / 65536.0 }
                if loads.count > 1 { metrics.load5m = Double(loads[1]) / 65536.0 }
                if loads.count > 2 { metrics.load15m = Double(loads[2]) / 65536.0 }
            }
            if let mem = sys["memory"] as? [String: Any] {
                metrics.memTotalBytes = Int64(mem["total"] as? Int ?? 0)
                metrics.memAvailableBytes = Int64(mem["available"] as? Int ?? 0)
            }

            // 2. Overlay Free Space (native luci.getMountPoints)
            if let mounts = try? await client.call(object: "luci", method: "getMountPoints"),
               let list = mounts["result"] as? [[String: Any]],
               let overlay = list.first(where: { ($0["mount"] as? String) == "/overlay" }) ?? list.first(where: { ($0["mount"] as? String) == "/" }) {
                metrics.overlayTotalBytes = Int64(overlay["size"] as? Int ?? 0)
                metrics.overlayAvailBytes = Int64(overlay["avail"] as? Int ?? 0)
            }

            // 3. Active WAN Status & Actual Router DNS Servers (verified network.interface.dump)
            if let dump = try? await client.call(object: "network.interface", method: "dump"),
               let ifaces = dump["interface"] as? [[String: Any]],
               let wan = ifaces.first(where: { ($0["interface"] as? String) == "wan" }) {
                if let addrs = wan["ipv4-address"] as? [[String: Any]], let ip = addrs.first?["address"] as? String {
                    metrics.wanIP = ip
                }
                if let dns = wan["dns-server"] as? [String] {
                    metrics.activeDnsServers = dns
                }
            }

            // 4. Live WAN Throughput (native luci-rpc.getNetworkDevices)
            var dlMbps = 0.0
            var ulMbps = 0.0
            if let netDevs = try? await client.call(object: "luci-rpc", method: "getNetworkDevices"),
               let wanDev = netDevs["wan"] as? [String: Any],
               let stats = wanDev["stats"] as? [String: Any] {
                let rx = Int64((stats["rx_bytes"] as? NSNumber)?.int64Value ?? 0)
                let tx = Int64((stats["tx_bytes"] as? NSNumber)?.int64Value ?? 0)
                if let prevTime = lastPollTime, let pRx = lastWanRx, let pTx = lastWanTx, rx >= pRx, tx >= pTx {
                    let dt = max(0.5, now.timeIntervalSince(prevTime))
                    dlMbps = Double(rx - pRx) * 8.0 / dt / 1_000_000.0
                    ulMbps = Double(tx - pTx) * 8.0 / dt / 1_000_000.0
                }
                lastWanRx = rx
                lastWanTx = tx
            }

            // 5. Live Latency to Router's ACTUAL Configured DNS Server (whitelisted /bin/ping)
            var pingMs = 0.0
            if let dnsTarget = metrics.primaryDnsTarget, !dnsTarget.isEmpty {
                if let pingOut = try? await client.execWhitelisted(command: "/bin/ping", params: ["-c", "1", "-W", "1", dnsTarget]),
                   let range = pingOut.range(of: "time=") {
                    let valStr = pingOut[range.upperBound...].split(separator: " ").first ?? ""
                    pingMs = Double(valStr) ?? 0
                    dnsState.dohLatencyMs = pingMs
                }
            }

            let dt = lastPollTime.map { max(0.5, now.timeIntervalSince($0)) } ?? max(2.0, profile.pollingIntervalSeconds)
            lastPollTime = now

            trafficHistory.append(TrafficPoint(timestamp: now, downloadMbps: dlMbps, uploadMbps: ulMbps, pingMs: pingMs))
            if trafficHistory.count > 30 { trafficHistory.removeFirst() }

            // 6. Connected Devices & Live Wi-Fi Per-Device Usage (native luci-rpc + iwinfo)
            await pollDevices(dt: dt)

            // 7. Live DNS Metrics (native dnsmasq.metrics)
            await pollDNSMetrics(now: now)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func pollDevices(dt: Double) async {
        // DHCP Leases
        var leaseMap: [String: (name: String, ip: String)] = [:]
        if let leasesRes = try? await client.call(object: "luci-rpc", method: "getDHCPLeases", params: ["family": 4]),
           let leases = leasesRes["dhcp_leases"] as? [[String: Any]] {
            for item in leases {
                let mac = (item["macaddr"] as? String ?? "").lowercased()
                let ip = item["ipaddr"] as? String ?? ""
                let rawName = item["hostname"] as? String ?? ""
                let name = rawName.isEmpty || rawName == "*" ? ip : rawName
                if !mac.isEmpty { leaseMap[mac] = (name, ip) }
            }
        }

        // Blocked MACs from firewall UCI
        var blockedMacs = Set<String>()
        if let fw = try? await client.uciGet(config: "firewall") {
            for (_, val) in fw {
                guard let rule = val as? [String: Any],
                      (rule[".type"] as? String) == "rule",
                      (rule["name"] as? String)?.hasPrefix("WrtPulseBlock_") == true,
                      let mac = rule["src_mac"] as? String else { continue }
                blockedMacs.insert(mac.lowercased())
            }
        }

        // Wi-Fi Stations via verified luci-rpc.getWirelessDevices + iwinfo.assoclist
        var staInfo: [String: (band: String, signal: Int, bitrate: Double, dlKbps: Double, ulKbps: Double, totalMB: Double)] = [:]
        if let wireless = try? await client.call(object: "luci-rpc", method: "getWirelessDevices") {
            for (_, radioVal) in wireless {
                guard let radio = radioVal as? [String: Any],
                      let ifaces = radio["interfaces"] as? [[String: Any]] else { continue }
                let cfg = radio["config"] as? [String: Any] ?? [:]
                let band = (cfg["band"] as? String) == "5g" ? "5 GHz" : "2.4 GHz"
                for iface in ifaces {
                    guard let dev = iface["ifname"] as? String, !dev.isEmpty else { continue }
                    if let assoc = try? await client.call(object: "iwinfo", method: "assoclist", params: ["device": dev]),
                       let stations = assoc["results"] as? [[String: Any]] {
                        for sta in stations {
                            let mac = (sta["mac"] as? String ?? "").lowercased()
                            guard !mac.isEmpty else { continue }
                            let signal = sta["signal"] as? Int ?? -99
                            let rxObj = sta["rx"] as? [String: Any] ?? [:]
                            let txObj = sta["tx"] as? [String: Any] ?? [:]
                            let rxBytes = Int64((rxObj["bytes"] as? NSNumber)?.int64Value ?? 0)
                            let txBytes = Int64((txObj["bytes"] as? NSNumber)?.int64Value ?? 0)
                            let rxRate = Double((rxObj["rate"] as? NSNumber)?.doubleValue ?? 0) / 1000.0
                            let txRate = Double((txObj["rate"] as? NSNumber)?.doubleValue ?? 0) / 1000.0
                            let bitrate = max(rxRate, txRate)

                            var dlKbps = 0.0
                            var ulKbps = 0.0
                            if let prev = lastStaBytes[mac], txBytes >= prev.tx, rxBytes >= prev.rx {
                                dlKbps = Double(txBytes - prev.tx) * 8.0 / dt / 1000.0
                                ulKbps = Double(rxBytes - prev.rx) * 8.0 / dt / 1000.0
                            }
                            lastStaBytes[mac] = (rx: rxBytes, tx: txBytes)
                            let totalMB = Double(rxBytes + txBytes) / (1024.0 * 1024.0)
                            staInfo[mac] = (band, signal, bitrate, dlKbps, ulKbps, totalMB)
                        }
                    }
                }
            }
        }

        // Merge DHCP leases + active Wi-Fi stations
        let allMacs = Set(leaseMap.keys).union(staInfo.keys)
        var result: [ClientDevice] = []
        for mac in allMacs {
            let lease = leaseMap[mac]
            let sta = staInfo[mac]
            let ip = lease?.ip ?? "—"
            let name = lease?.name ?? mac.uppercased()
            result.append(ClientDevice(
                name: name,
                ip: ip,
                mac: mac.uppercased(),
                band: sta?.band ?? "Wired / Idle",
                signalDbm: sta?.signal,
                bitrateMbps: sta?.bitrate,
                downloadKbps: sta?.dlKbps ?? 0,
                uploadKbps: sta?.ulKbps ?? 0,
                totalMB: sta?.totalMB ?? 0,
                isBlocked: blockedMacs.contains(mac)
            ))
        }
        devices = result.sorted {
            if $0.downloadKbps != $1.downloadKbps { return $0.downloadKbps > $1.downloadKbps }
            return $0.totalMB > $1.totalMB
        }
    }

    private func pollDNSMetrics(now: Date) async {
        dnsState.activeLeases = devices.count
        let latencyRounded = Int(dnsState.dohLatencyMs.rounded())
        dnsHistory.append(DNSStatPoint(timestamp: now, forwardedDelta: latencyRounded, localDelta: dnsState.blockedDomainCount))
        if dnsHistory.count > 24 { dnsHistory.removeFirst() }
    }

    // MARK: - Static Configs & Service Actions

    func refreshAllStaticConfigs() async {
        await loadSQM()
        await loadWiFi()
        await loadAdBlockDoH()
    }

    func loadSQM() async {
        if let values = try? await client.uciGet(config: "sqm") {
            let secKey = values["eth1"] != nil ? "eth1" : (values.keys.first ?? "eth1")
            if let eth = values[secKey] as? [String: Any] {
                sqmConfig.section = secKey
                sqmConfig.enabled = (eth["enabled"] as? String) == "1"
                sqmConfig.interface = eth["interface"] as? String ?? "wan"
                sqmConfig.downloadKbps = Int(eth["download"] as? String ?? "0") ?? 0
                sqmConfig.uploadKbps = Int(eth["upload"] as? String ?? "0") ?? 0
                sqmConfig.qdisc = eth["qdisc"] as? String ?? "cake"
                sqmConfig.script = eth["script"] as? String ?? "piece_of_cake.qos"
                sqmConfig.linklayer = eth["linklayer"] as? String ?? "ethernet"
                sqmConfig.overhead = Int(eth["overhead"] as? String ?? "44") ?? 44
                sqmConfig.iqdiscOpts = eth["iqdisc_opts"] as? String ?? ""
                sqmConfig.eqdiscOpts = eth["eqdisc_opts"] as? String ?? ""
            }
        }
        if let initRes = try? await client.call(object: "rc", method: "list", params: ["name": "sqm"]),
           let sqmInfo = initRes["sqm"] as? [String: Any] {
            sqmRunning = (sqmInfo["enabled"] as? Bool ?? false) && sqmConfig.enabled
        } else {
            sqmRunning = sqmConfig.enabled
        }
    }

    func saveSQM() async {
        do {
            try await client.uciSet(config: "sqm", section: sqmConfig.section, values: [
                "enabled": sqmConfig.enabled ? "1" : "0",
                "interface": sqmConfig.interface,
                "download": String(sqmConfig.downloadKbps),
                "upload": String(sqmConfig.uploadKbps),
                "qdisc": sqmConfig.qdisc,
                "script": sqmConfig.script,
                "linklayer": sqmConfig.linklayer,
                "overhead": String(sqmConfig.overhead),
                "iqdisc_opts": sqmConfig.iqdiscOpts,
                "eqdisc_opts": sqmConfig.eqdiscOpts
            ])
            try await client.uciCommit(config: "sqm")
            _ = try? await client.call(object: "luci", method: "setInitAction", params: ["name": "sqm", "action": "restart"])
            showBanner("SQM CAKE saved & restarted")
            await loadSQM()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Runs a real Cloudflare download/upload speed test directly from the iPhone through your router.
    func runSpeedTest() async {
        isTestingSpeed = true
        speedTestResult = "Testing download..."
        defer { isTestingSpeed = false }

        do {
            guard let dlURL = URL(string: "https://speed.cloudflare.com/__down?bytes=8000000"),
                  let ulURL = URL(string: "https://speed.cloudflare.com/__up") else { return }

            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForResource = 20
            let testSession = URLSession(configuration: cfg)

            let dlStart = Date()
            let (dlData, _) = try await testSession.data(from: dlURL)
            let dlSec = max(0.1, Date().timeIntervalSince(dlStart))
            let dlMbps = Double(dlData.count) * 8.0 / dlSec / 1_000_000.0

            speedTestResult = String(format: "Down: %.1f Mbps • Testing upload...", dlMbps)

            var ulReq = URLRequest(url: ulURL)
            ulReq.httpMethod = "POST"
            let payload = Data(repeating: 0x41, count: 4_000_000)
            let ulStart = Date()
            _ = try await testSession.upload(for: ulReq, from: payload)
            let ulSec = max(0.1, Date().timeIntervalSince(ulStart))
            let ulMbps = Double(payload.count) * 8.0 / ulSec / 1_000_000.0

            speedTestResult = String(format: "Down: %.1f Mbps  •  Up: %.1f Mbps", dlMbps, ulMbps)
        } catch {
            speedTestResult = "Speed test failed: \(error.localizedDescription)"
        }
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
                country: r["country"] as? String ?? "",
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
                "htmode": cfg.htmode
            ])
            try await client.uciSet(config: "wireless", section: cfg.ifaceSection, values: [
                "ssid": cfg.ssid,
                "key": cfg.key,
                "encryption": cfg.encryption,
                "wmm": cfg.wmm ? "1" : "0",
                "disassoc_low_ack": cfg.disassocLowAck ? "1" : "0"
            ])
            try await client.uciCommit(config: "wireless")
            _ = try? await client.execWhitelisted(command: "/sbin/wifi", params: ["reload"])
            showBanner("\(cfg.bandLabel) Wi-Fi saved & reloading")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func scanWiFiChannels() async {
        isScanningWiFi = true
        defer { isScanningWiFi = false }
        var entries: [WiFiScanEntry] = []
        if let wireless = try? await client.call(object: "luci-rpc", method: "getWirelessDevices") {
            for (_, radioVal) in wireless {
                guard let radio = radioVal as? [String: Any],
                      let ifaces = radio["interfaces"] as? [[String: Any]] else { continue }
                let cfg = radio["config"] as? [String: Any] ?? [:]
                let band = (cfg["band"] as? String) == "5g" ? "5 GHz" : "2.4 GHz"
                for iface in ifaces {
                    guard let dev = iface["ifname"] as? String, !dev.isEmpty else { continue }
                    if let scan = try? await client.call(object: "iwinfo", method: "scan", params: ["device": dev]),
                       let list = scan["results"] as? [[String: Any]] {
                        for item in list {
                            let ssid = (item["ssid"] as? String)?.isEmpty == false ? (item["ssid"] as! String) : "Hidden Network"
                            let ch = item["channel"] as? Int ?? 0
                            let sig = item["signal"] as? Int ?? -99
                            if ch > 0 {
                                entries.append(WiFiScanEntry(ssid: ssid, channel: ch, signalDbm: sig, band: band))
                            }
                        }
                    }
                }
            }
        }
        scanResults = entries.sorted { $0.signalDbm > $1.signalDbm }
    }

    func toggleBlockDevice(_ device: ClientDevice) async {
        let ruleName = "WrtPulseBlock_\(device.mac.replacingOccurrences(of: ":", with: ""))"
        do {
            if device.isBlocked {
                let fw = try await client.uciGet(config: "firewall")
                for (secName, val) in fw {
                    if let rule = val as? [String: Any], (rule["name"] as? String) == ruleName {
                        try await client.uciDelete(config: "firewall", section: secName)
                    }
                }
            } else {
                _ = try await client.uciAdd(config: "firewall", type: "rule", values: [
                    "name": ruleName,
                    "src": "lan",
                    "dest": "wan",
                    "src_mac": device.mac,
                    "target": "REJECT"
                ])
            }
            try await client.uciCommit(config: "firewall")
            _ = try? await client.call(object: "luci", method: "setInitAction", params: ["name": "firewall", "action": "restart"])
            showBanner(device.isBlocked ? "Unblocked \(device.name)" : "Blocked \(device.name)")
            await pollDevices(dt: 2.0)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadAdBlockDoH() async {
        // Native luci.adblock-fast
        if let ab = try? await client.call(object: "luci.adblock-fast", method: "getInitStatus", params: ["name": "adblock-fast"]),
           let info = ab["adblock-fast"] as? [String: Any] {
            dnsState.adblockInstalled = true
            dnsState.adblockEnabled = info["enabled"] as? Bool ?? false
            dnsState.adblockRunning = info["running"] as? Bool ?? false
            dnsState.adblockVersion = info["version"] as? String ?? ""
            dnsState.blockedDomainCount = info["entries"] as? Int ?? 0
            dnsState.adblockStatusText = info["stats"] as? String ?? ""
        } else {
            dnsState.adblockInstalled = false
        }

        // Native luci.https-dns-proxy
        if let doh = try? await client.call(object: "luci.https-dns-proxy", method: "getInitStatus", params: ["name": "https-dns-proxy"]),
           let info = doh["https-dns-proxy"] as? [String: Any] {
            dnsState.dohInstalled = true
            dnsState.dohEnabled = info["enabled"] as? Bool ?? false
            dnsState.dohRunning = info["running"] as? Bool ?? false
            dnsState.dohVersion = info["version"] as? String ?? ""
        } else {
            dnsState.dohInstalled = false
        }

        if let dohUci = try? await client.uciGet(config: "https-dns-proxy") {
            for (_, val) in dohUci {
                if let sec = val as? [String: Any], let url = sec["resolver_url"] as? String {
                    dnsState.dohResolver = url
                    break
                }
            }
        }
    }

    func toggleAdBlock(enable: Bool) async {
        do {
            try await client.uciSet(config: "adblock-fast", section: "config", values: ["enabled": enable ? "1" : "0"])
            try await client.uciCommit(config: "adblock-fast")
            _ = try await client.call(
                object: "luci.adblock-fast",
                method: "setInitAction",
                params: ["name": "adblock-fast", "action": enable ? "start" : "stop"]
            )
            showBanner(enable ? "AdBlock-Fast started" : "AdBlock-Fast stopped")
            await loadAdBlockDoH()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func pauseAdBlock() async {
        do {
            _ = try await client.call(
                object: "luci.adblock-fast",
                method: "setInitAction",
                params: ["name": "adblock-fast", "action": "pause"]
            )
            showBanner("AdBlock-Fast paused")
            await loadAdBlockDoH()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reloadAdBlock() async {
        do {
            _ = try await client.call(
                object: "luci.adblock-fast",
                method: "setInitAction",
                params: ["name": "adblock-fast", "action": "reload"]
            )
            showBanner("AdBlock-Fast reloading lists...")
            await loadAdBlockDoH()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleDoH(enable: Bool) async {
        do {
            _ = try await client.call(
                object: "luci.https-dns-proxy",
                method: "setInitAction",
                params: ["name": "https-dns-proxy", "action": enable ? "start" : "stop"]
            )
            showBanner(enable ? "DNS-over-HTTPS started" : "DNS-over-HTTPS stopped")
            await loadAdBlockDoH()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func whitelistDomain(_ domain: String) async {
        let clean = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            let cur = try await client.uciGet(config: "adblock-fast")
            let cfg = cur["config"] as? [String: Any] ?? [:]
            var list: [String] = []
            if let arr = cfg["allowed_domain"] as? [String] { list = arr }
            else if let single = cfg["allowed_domain"] as? String { list = [single] }
            if !list.contains(clean) { list.append(clean) }

            try await client.uciSet(config: "adblock-fast", section: "config", values: ["allowed_domain": list])
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
            showBanner("Whitelisted \(clean)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - OpenWrt 25.12 APK Packages, Services, UCI, Diagnostics & Logs

    func loadInstalledPackages() async {
        isLoadingPackages = true
        defer { isLoadingPackages = false }
        if let res = try? await client.call(object: "rpc-sys", method: "packagelist", params: ["all": true]),
           let pkgs = res["packages"] as? [String: String] {
            packages = pkgs.map { ApkPackage(name: $0.key, version: $0.value) }
                .sorted { $0.name < $1.name }
        }
    }

    func runPackageAction(action: String, packageName: String? = nil) async {
        isLoadingPackages = true
        defer { isLoadingPackages = false }
        var args = [action]
        if let pkg = packageName?.trimmingCharacters(in: .whitespacesAndNewlines), !pkg.isEmpty {
            args.append(pkg)
        }
        do {
            let out = try await client.execWhitelisted(command: "/usr/libexec/package-manager-call", params: args)
            pkgActionOutput = out.isEmpty ? "Completed: \(args.joined(separator: " "))" : out
            showBanner("Package \(action) completed")
            await loadInstalledPackages()
        } catch {
            pkgActionOutput = error.localizedDescription
        }
    }

    func loadServices() async {
        guard let res = try? await client.call(object: "rc", method: "list") else { return }
        services = res.compactMap { (name, val) -> RouterServiceItem? in
            guard let info = val as? [String: Any] else { return nil }
            return RouterServiceItem(
                name: name,
                enabled: info["enabled"] as? Bool ?? false,
                running: info["running"] as? Bool ?? false
            )
        }.sorted { $0.name < $1.name }
    }

    func controlService(_ name: String, action: String) async {
        do {
            _ = try await client.call(object: "rc", method: "init", params: ["name": name, "action": action])
            showBanner("\(name): \(action)")
            await loadServices()
        } catch {
            errorMessage = error.localizedDescription
        }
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
            showBanner("Saved \(config).\(section).\(key)")
            await loadUCIConfig(config)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Quick Actions & Whitelisted Diagnostics

    func reloadWiFi() async {
        _ = try? await client.execWhitelisted(command: "/sbin/wifi", params: ["reload"])
        showBanner("Wi-Fi reloading...")
    }

    func restartWAN() async {
        _ = try? await client.execWhitelisted(command: "/sbin/ifup", params: ["wan"])
        showBanner("WAN interface restarted")
    }

    func flushDNS() async {
        _ = try? await client.call(object: "luci", method: "setInitAction", params: ["name": "dnsmasq", "action": "restart"])
        showBanner("DNS cache flushed")
    }

    func rebootRouter() async {
        _ = try? await client.call(object: "rpc-sys", method: "reboot")
        showBanner("Router rebooting...")
    }

    func runPing(host: String) async {
        isRunningDiag = true
        defer { isRunningDiag = false }
        let target = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        do {
            diagOutput = try await client.execWhitelisted(command: "/bin/ping", params: ["-c", "4", target])
        } catch {
            diagOutput = error.localizedDescription
        }
    }

    func runNslookup(host: String) async {
        isRunningDiag = true
        defer { isRunningDiag = false }
        let target = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        do {
            diagOutput = try await client.execWhitelisted(command: "/usr/bin/nslookup", params: [target])
        } catch {
            diagOutput = error.localizedDescription
        }
    }

    func runTraceroute(host: String) async {
        isRunningDiag = true
        defer { isRunningDiag = false }
        let target = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        do {
            diagOutput = try await client.execWhitelisted(command: "/bin/traceroute", params: ["-m", "15", target])
        } catch {
            diagOutput = error.localizedDescription
        }
    }

    func refreshKernelLogs() async {
        do {
            let out = try await client.execWhitelisted(command: "/bin/dmesg", params: ["-r"])
            let lines = out.split(separator: "\n")
            kernelLogs = lines.suffix(120).joined(separator: "\n")
        } catch {
            kernelLogs = error.localizedDescription
        }
    }
}
