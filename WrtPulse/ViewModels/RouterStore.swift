import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class RouterStore {
    // Multi-Router State
    var profiles: [RouterProfile] = []
    var activeProfileId: UUID? = nil
    var password: String = ""
    var route: ConnectionRoute = .disconnected
    var selectedTab: AppTab = .overview
    var errorMessage: String? = nil
    var statusBanner: String? = nil

    var activeProfile: RouterProfile {
        if let id = activeProfileId, let found = profiles.first(where: { $0.id == id }) {
            return found
        }
        return profiles.first ?? RouterProfile()
    }

    var hasConfiguredRouter: Bool {
        profiles.contains(where: { $0.isConfigured })
    }

    // Telemetry & History
    var metrics = SystemMetrics()
    var interfaces: [InterfaceStat] = []
    var selectedTrafficInterface: String = "wan"
    var interfaceTrafficHistory: [String: [TrafficPoint]] = [:]
    var connectionHistory: [ConnectionPoint] = []
    var systemHistory: [SystemPoint] = []
    var topFlows: [ActiveFlow] = []
    var tcpCount: Int = 0
    var udpCount: Int = 0
    var otherCount: Int = 0

    // Devices & Wi-Fi
    var devices: [ClientDevice] = []
    var deviceSpeedHistory: [String: [DeviceSpeedSample]] = [:]
    var wifi2G = WiFiConfig(radioSection: "radio0", ifaceSection: "default_radio0", bandLabel: "2.4 GHz")
    var wifi5G = WiFiConfig(radioSection: "radio1", ifaceSection: "default_radio1", bandLabel: "5 GHz")
    var scanResults: [WiFiScanEntry] = []
    var isScanningWiFi = false

    // SQM, DNS/AdBlock, Firewall, Health, LEDs, Packages, Services, UCI, Diag
    var sqmConfig = SQMConfig()
    var sqmRunning = false
    var speedTestResult = ""
    var isTestingSpeed = false

    var dnsState = AdBlockDoHState()
    var portForwards: [PortForwardRule] = []
    var staticLeases: [StaticLeaseItem] = []
    var processes: [RouterProcessItem] = []
    var wanPeerDNS: Bool = false
    var wanCustomDNS: String = ""
    var leds: [RouterLEDItem] = []
    var packages: [ApkPackage] = []
    var isLoadingPackages = false
    var pkgActionOutput = ""
    var services: [RouterServiceItem] = []
    var uciSections: [UCISectionItem] = []
    var kernelLogs = ""
    var diagOutput = ""
    var isRunningDiag = false

    // Internal
    @ObservationIgnored private var client: UbusClient
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var lastIfaceBytes: [String: (rx: Int64, tx: Int64)] = [:]
    @ObservationIgnored private var lastStaBytes: [String: (rx: Int64, tx: Int64)] = [:]
    @ObservationIgnored private var lastPollTime: Date?
    @ObservationIgnored private var isPolling = false

    init() {
        let loaded = KeychainService.loadProfiles()
        self.profiles = loaded.profiles
        self.activeProfileId = loaded.activeId
        let active = loaded.profiles.first(where: { $0.id == loaded.activeId }) ?? loaded.profiles.first ?? RouterProfile()
        let pw = loaded.activeId.map { KeychainService.loadPassword(for: $0) } ?? ""
        self.password = pw
        self.client = UbusClient(profile: active, password: pw)
    }

    // MARK: - Multi-Router Management

    func saveOrAddRouter(_ profile: RouterProfile, password: String) async {
        if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        activeProfileId = profile.id
        self.password = password
        KeychainService.saveProfiles(profiles, activeId: activeProfileId)
        KeychainService.savePassword(password, for: profile.id)
        await switchToRouter(profile)
    }

    func switchToRouter(_ profile: RouterProfile) async {
        stopPolling()
        activeProfileId = profile.id
        let pw = KeychainService.loadPassword(for: profile.id)
        self.password = pw
        KeychainService.saveProfiles(profiles, activeId: activeProfileId)

        // Reset live buffers cleanly
        route = .disconnected
        metrics = SystemMetrics()
        interfaces = []
        interfaceTrafficHistory = [:]
        connectionHistory = []
        systemHistory = []
        topFlows = []
        devices = []
        deviceSpeedHistory = [:]
        lastIfaceBytes = [:]
        lastStaBytes = [:]
        lastPollTime = nil

        await client.updateCredentials(profile: profile, password: pw)
        await connectAndStartPolling()
    }

    func deleteRouter(_ profile: RouterProfile) async {
        stopPolling()
        profiles.removeAll { $0.id == profile.id }
        KeychainService.deletePassword(for: profile.id)
        if activeProfileId == profile.id {
            activeProfileId = profiles.first?.id
        }
        KeychainService.saveProfiles(profiles, activeId: activeProfileId)
        if let next = profiles.first {
            await switchToRouter(next)
        } else {
            route = .disconnected
            metrics = SystemMetrics()
            devices = []
        }
    }

    func updateActiveProfileSettings(_ mutate: (inout RouterProfile) -> Void) {
        guard let idx = profiles.firstIndex(where: { $0.id == activeProfileId }) else { return }
        mutate(&profiles[idx])
        KeychainService.saveProfiles(profiles, activeId: activeProfileId)
        if profiles[idx].autoRefresh {
            startPolling()
        } else {
            stopPolling()
        }
    }

    // MARK: - Connection & Parallel High-Speed Polling

    func connectAndStartPolling() async {
        guard hasConfiguredRouter else { return }
        errorMessage = nil
        do {
            route = try await client.connect()
            await loadBoardInfo()
            await refreshAllStaticConfigs()
            await pollLiveTelemetry()
            if activeProfile.autoRefresh {
                startPolling()
            }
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
                let delayNs = UInt64(max(2.0, self.activeProfile.pollingIntervalSeconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: delayNs)
                if Task.isCancelled { return }
                if self.activeProfile.autoRefresh {
                    await self.pollLiveTelemetry()
                }
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func showBanner(_ text: String) {
        statusBanner = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if self?.statusBanner == text { self?.statusBanner = nil }
        }
    }

    private func loadBoardInfo() async {
        if let board = try? await client.call(object: "system", method: "board") {
            metrics.hostname = board["hostname"] as? String ?? ""
            metrics.model = board["model"] as? String ?? ""
            metrics.processor = board["system"] as? String ?? ""
            metrics.kernel = board["kernel"] as? String ?? ""
            if let release = board["release"] as? [String: Any],
               let ver = release["version"] as? String {
                metrics.openwrtVersion = ver
            }
        }
    }

    func pollLiveTelemetry() async {
        guard !isPolling else { return }
        isPolling = true
        defer { isPolling = false }

        let now = Date()
        let dt = lastPollTime.map { max(0.5, now.timeIntervalSince($0)) } ?? max(2.0, activeProfile.pollingIntervalSeconds)

        do {
            // Parallel batch of all fast native uBus calls (~150ms total!)
            async let sysReq = client.call(object: "system", method: "info")
            async let mountsReq = try? client.call(object: "luci", method: "getMountPoints")
            async let wanDumpReq = try? client.call(object: "network.interface", method: "dump")
            async let netDevsReq = try? client.call(object: "luci-rpc", method: "getNetworkDevices")
            async let leasesReq = try? client.call(object: "luci-rpc", method: "getDHCPLeases", params: ["family": 4])
            async let wirelessReq = try? client.call(object: "luci-rpc", method: "getWirelessDevices")
            async let conntrackReq = try? client.call(object: "luci", method: "getConntrackList")

            let sys = try await sysReq
            let mounts = await mountsReq
            let wanDump = await wanDumpReq
            let netDevs = await netDevsReq
            let leases = await leasesReq
            let wireless = await wirelessReq
            let conntrack = await conntrackReq

            errorMessage = nil

            // 1. System Metrics
            var m = metrics
            m.uptimeSeconds = sys["uptime"] as? Int ?? m.uptimeSeconds
            if let loads = sys["load"] as? [Int] {
                if loads.count > 0 { m.load1m = Double(loads[0]) / 65536.0 }
                if loads.count > 1 { m.load5m = Double(loads[1]) / 65536.0 }
                if loads.count > 2 { m.load15m = Double(loads[2]) / 65536.0 }
            }
            if let mem = sys["memory"] as? [String: Any] {
                m.memTotalBytes = Int64(mem["total"] as? Int ?? 0)
                m.memAvailableBytes = Int64(mem["available"] as? Int ?? 0)
            }

            // 2. Storage (/overlay & /tmp)
            if let list = mounts?["result"] as? [[String: Any]] {
                if let ov = list.first(where: { ($0["mount"] as? String) == "/overlay" }) ?? list.first(where: { ($0["mount"] as? String) == "/" }) {
                    m.overlayTotalBytes = Int64(ov["size"] as? Int ?? 0)
                    m.overlayAvailBytes = Int64(ov["avail"] as? Int ?? 0)
                }
                if let tmp = list.first(where: { ($0["mount"] as? String) == "/tmp" }) {
                    m.tmpTotalBytes = Int64(tmp["size"] as? Int ?? 0)
                    m.tmpAvailBytes = Int64(tmp["avail"] as? Int ?? 0)
                }
            }

            // 3. WAN / LAN IPs & Actual Configured DNS Servers
            if let ifaces = wanDump?["interface"] as? [[String: Any]] {
                if let wan = ifaces.first(where: { ($0["interface"] as? String) == "wan" }) {
                    if let addrs = wan["ipv4-address"] as? [[String: Any]], let ip = addrs.first?["address"] as? String {
                        m.wanIP = ip
                    }
                    if let dns = wan["dns-server"] as? [String] {
                        m.activeDnsServers = dns
                    }
                }
                if let lan = ifaces.first(where: { ($0["interface"] as? String) == "lan" }),
                   let addrs = lan["ipv4-address"] as? [[String: Any]], let ip = addrs.first?["address"] as? String {
                    m.lanIP = ip
                }
            }

            // 4. Latency to Router's ACTUAL Configured DNS Server
            var pingMs = 0.0
            if let dnsTarget = m.primaryDnsTarget, !dnsTarget.isEmpty {
                if let pingOut = try? await client.execWhitelisted(command: "/bin/ping", params: ["-c", "1", "-W", "1", dnsTarget]),
                   let range = pingOut.range(of: "time=") {
                    let valStr = pingOut[range.upperBound...].split(separator: " ").first ?? ""
                    pingMs = Double(valStr) ?? 0
                    dnsState.dohLatencyMs = pingMs
                }
            }

            // 5. Per-Interface Traffic (wan, br-lan, ifb4wan, eth0)
            let trackedNames = ["ifb4wan", "wan", "br-lan", "eth0"]
            var newIfaces: [InterfaceStat] = []
            if let devMap = netDevs {
                for name in trackedNames {
                    guard let dev = devMap[name] as? [String: Any],
                          let stats = dev["stats"] as? [String: Any] else { continue }
                    let rx = Int64((stats["rx_bytes"] as? NSNumber)?.int64Value ?? 0)
                    let tx = Int64((stats["tx_bytes"] as? NSNumber)?.int64Value ?? 0)
                    let isUp = (dev["up"] as? Bool) ?? true
                    var dl = 0.0
                    var ul = 0.0
                    if let prev = lastIfaceBytes[name], rx >= prev.rx, tx >= prev.tx {
                        dl = Double(rx - prev.rx) * 8.0 / dt / 1_000_000.0
                        ul = Double(tx - prev.tx) * 8.0 / dt / 1_000_000.0
                    }
                    lastIfaceBytes[name] = (rx, tx)
                    newIfaces.append(InterfaceStat(name: name, up: isUp, rxBytes: rx, txBytes: tx, downloadMbps: dl, uploadMbps: ul))

                    var hist = interfaceTrafficHistory[name] ?? []
                    hist.append(TrafficPoint(timestamp: now, downloadMbps: dl, uploadMbps: ul, pingMs: pingMs))
                    if hist.count > 60 { hist.removeFirst() }
                    interfaceTrafficHistory[name] = hist
                }
            }
            interfaces = newIfaces

            // 6. Connections (TCP / UDP / Other + Top 10 Flows + Per-IP Connection Count)
            var tcp = 0, udp = 0, other = 0
            var ipConnCount: [String: Int] = [:]
            var flows: [ActiveFlow] = []
            if let list = conntrack?["result"] as? [[String: Any]] {
                m.totalConnections = list.count
                for entry in list {
                    let proto = (entry["layer4"] as? String ?? "other").uppercased()
                    if proto == "TCP" { tcp += 1 }
                    else if proto == "UDP" { udp += 1 }
                    else { other += 1 }

                    let src = entry["src"] as? String ?? ""
                    let dst = entry["dst"] as? String ?? ""
                    let sport = entry["sport"] as? Int ?? 0
                    let dport = entry["dport"] as? Int ?? 0
                    let bytes = Int64((entry["bytes"] as? NSNumber)?.int64Value ?? 0)
                    if src.hasPrefix("192.168.") { ipConnCount[src, default: 0] += 1 }
                    if bytes > 0 {
                        flows.append(ActiveFlow(proto: proto, src: "\(src):\(sport)", dst: "\(dst):\(dport)", bytes: bytes))
                    }
                }
            }
            tcpCount = tcp
            udpCount = udp
            otherCount = other
            topFlows = flows.sorted { $0.bytes > $1.bytes }.prefix(10).map { $0 }
            connectionHistory.append(ConnectionPoint(timestamp: now, tcp: tcp, udp: udp, other: other))
            if connectionHistory.count > 60 { connectionHistory.removeFirst() }

            // Commit system metrics & system history once
            metrics = m
            systemHistory.append(SystemPoint(
                timestamp: now,
                cpuPercent: m.cpuUsagePercent,
                memPercent: m.memUsedPercent,
                load1m: m.load1m,
                load5m: m.load5m,
                load15m: m.load15m
            ))
            if systemHistory.count > 60 { systemHistory.removeFirst() }

            // 7. Connected Devices (DHCP + iwinfo + conntrack counts)
            await updateDevices(leasesRes: leases, wirelessRes: wireless, ipConnCount: ipConnCount, dt: dt, now: now)
            lastPollTime = now
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateDevices(
        leasesRes: [String: Any]?,
        wirelessRes: [String: Any]?,
        ipConnCount: [String: Int],
        dt: Double,
        now: Date
    ) async {
        var leaseMap: [String: (name: String, ip: String)] = [:]
        if let list = leasesRes?["dhcp_leases"] as? [[String: Any]] {
            for item in list {
                let mac = (item["macaddr"] as? String ?? "").lowercased()
                let ip = item["ipaddr"] as? String ?? ""
                let rawName = item["hostname"] as? String ?? ""
                let name = rawName.isEmpty || rawName == "*" ? ip : rawName
                if !mac.isEmpty { leaseMap[mac] = (name, ip) }
            }
        }

        // Static leases & blocked MACs
        var staticMacs = Set<String>()
        if let dhcpUci = try? await client.uciGet(config: "dhcp") {
            for (_, val) in dhcpUci {
                if let host = val as? [String: Any], (host[".type"] as? String) == "host",
                   let mac = host["mac"] as? String {
                    staticMacs.insert(mac.lowercased())
                }
            }
        }
        var blockedMacs = Set<String>()
        if let fwUci = try? await client.uciGet(config: "firewall") {
            for (_, val) in fwUci {
                if let rule = val as? [String: Any], (rule[".type"] as? String) == "rule",
                   (rule["name"] as? String)?.hasPrefix("WrtPulseBlock_") == true,
                   let mac = rule["src_mac"] as? String {
                    blockedMacs.insert(mac.lowercased())
                }
            }
        }

        // Parallel iwinfo.assoclist across all Wi-Fi interfaces
        var staInfo: [String: (band: String, ssid: String, ifname: String, signal: Int, bitrate: Double, dlKbps: Double, ulKbps: Double, totalMB: Double)] = [:]
        var count2G = 0
        var count5G = 0
        if let wireless = wirelessRes {
            for (_, radioVal) in wireless {
                guard let radio = radioVal as? [String: Any],
                      let ifaces = radio["interfaces"] as? [[String: Any]] else { continue }
                let cfg = radio["config"] as? [String: Any] ?? [:]
                let is5G = (cfg["band"] as? String) == "5g"
                let band = is5G ? "5 GHz" : "2.4 GHz"
                for iface in ifaces {
                    guard let dev = iface["ifname"] as? String, !dev.isEmpty else { continue }
                    let icfg = iface["config"] as? [String: Any] ?? [:]
                    let ssid = icfg["ssid"] as? String ?? band
                    if let assoc = try? await client.call(object: "iwinfo", method: "assoclist", params: ["device": dev]),
                       let stations = assoc["results"] as? [[String: Any]] {
                        if is5G { count5G += stations.count } else { count2G += stations.count }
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

                            var dlKbps = 0.0, ulKbps = 0.0
                            if let prev = lastStaBytes[mac], txBytes >= prev.tx, rxBytes >= prev.rx {
                                dlKbps = Double(txBytes - prev.tx) * 8.0 / dt / 1000.0
                                ulKbps = Double(rxBytes - prev.rx) * 8.0 / dt / 1000.0
                            }
                            lastStaBytes[mac] = (rx: rxBytes, tx: txBytes)
                            let totalMB = Double(rxBytes + txBytes) / (1024.0 * 1024.0)
                            staInfo[mac] = (band, ssid, dev, signal, max(rxRate, txRate), dlKbps, ulKbps, totalMB)

                            var hist = deviceSpeedHistory[mac] ?? []
                            hist.append(DeviceSpeedSample(timestamp: now, downloadKbps: dlKbps, uploadKbps: ulKbps))
                            if hist.count > 30 { hist.removeFirst() }
                            deviceSpeedHistory[mac] = hist
                        }
                    }
                }
            }
        }
        wifi2G.clientCount = count2G
        wifi5G.clientCount = count5G

        let allMacs = Set(leaseMap.keys).union(staInfo.keys)
        var built: [ClientDevice] = []
        for mac in allMacs {
            let lease = leaseMap[mac]
            let sta = staInfo[mac]
            let ip = lease?.ip ?? "—"
            let name = lease?.name ?? mac.uppercased()
            let conns = ipConnCount[ip] ?? 0
            let isOnline = sta != nil || conns > 0
            built.append(ClientDevice(
                name: name,
                ip: ip,
                mac: mac.uppercased(),
                vendor: MACVendorLookup.vendor(for: mac),
                band: sta?.band ?? (conns > 0 ? "Wired" : "Offline"),
                ssid: sta?.ssid ?? (conns > 0 ? "Ethernet" : "—"),
                ifname: sta?.ifname ?? "",
                isOnline: isOnline,
                signalDbm: sta?.signal,
                bitrateMbps: sta?.bitrate,
                downloadKbps: sta?.dlKbps ?? 0,
                uploadKbps: sta?.ulKbps ?? 0,
                totalMB: sta?.totalMB ?? 0,
                connections: conns,
                isBlocked: blockedMacs.contains(mac),
                isStaticIP: staticMacs.contains(mac)
            ))
        }
        devices = built.sorted {
            if $0.isOnline != $1.isOnline { return $0.isOnline }
            return ($0.downloadKbps + $0.uploadKbps) > ($1.downloadKbps + $1.uploadKbps)
        }
    }

    // MARK: - Device Detail Actions (ALL PRO Features Included)

    func renameDevice(_ device: ClientDevice, newName: String) async {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        await upsertStaticHost(mac: device.mac, ip: device.ip, name: clean)
        showBanner("Renamed to \(clean)")
    }

    func pinStaticIP(_ device: ClientDevice, ip: String) async {
        let cleanIP = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanIP.isEmpty else { return }
        await upsertStaticHost(mac: device.mac, ip: cleanIP, name: device.name)
        showBanner("Pinned \(device.name) → \(cleanIP)")
    }

    private func upsertStaticHost(mac: String, ip: String, name: String) async {
        do {
            let dhcp = try await client.uciGet(config: "dhcp")
            var existingSec: String?
            for (sec, val) in dhcp {
                if let h = val as? [String: Any], (h[".type"] as? String) == "host",
                   (h["mac"] as? String)?.lowercased() == mac.lowercased() {
                    existingSec = sec
                    break
                }
            }
            if let sec = existingSec {
                try await client.uciSet(config: "dhcp", section: sec, values: ["name": name, "ip": ip, "mac": mac])
            } else {
                _ = try await client.uciAdd(config: "dhcp", type: "host", values: ["name": name, "ip": ip, "mac": mac])
            }
            try await client.uciCommit(config: "dhcp")
            _ = try? await client.call(object: "rc", method: "init", params: ["name": "dnsmasq", "action": "restart"])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func kickWiFiClient(_ device: ClientDevice) async {
        guard !device.ifname.isEmpty else {
            showBanner("Device is not on Wi-Fi")
            return
        }
        do {
            _ = try await client.call(
                object: "hostapd.\(device.ifname)",
                method: "del_client",
                params: ["addr": device.mac.lowercased(), "reason": 5, "deauth": true, "ban_time": 10000]
            )
            showBanner("Disconnected \(device.name)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleBlockDevice(_ device: ClientDevice) async {
        let ruleName = "WrtPulseBlock_\(device.mac.replacingOccurrences(of: ":", with: ""))"
        do {
            if device.isBlocked {
                let fw = try await client.uciGet(config: "firewall")
                for (sec, val) in fw {
                    if let r = val as? [String: Any], (r["name"] as? String) == ruleName {
                        try await client.uciDelete(config: "firewall", section: sec)
                    }
                }
            } else {
                _ = try await client.uciAdd(config: "firewall", type: "rule", values: [
                    "name": ruleName, "src": "lan", "dest": "wan", "src_mac": device.mac, "target": "REJECT"
                ])
            }
            try await client.uciCommit(config: "firewall")
            _ = try? await client.call(object: "rc", method: "init", params: ["name": "firewall", "action": "restart"])
            showBanner(device.isBlocked ? "Unblocked \(device.name)" : "Blocked \(device.name)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addTimeControlRule(device: ClientDevice, startTime: String, stopTime: String) async {
        let ruleName = "WrtPulseTime_\(device.mac.replacingOccurrences(of: ":", with: ""))"
        do {
            _ = try await client.uciAdd(config: "firewall", type: "rule", values: [
                "name": ruleName,
                "src": "lan",
                "dest": "wan",
                "src_mac": device.mac,
                "start_time": startTime,
                "stop_time": stopTime,
                "target": "REJECT"
            ])
            try await client.uciCommit(config: "firewall")
            _ = try? await client.call(object: "rc", method: "init", params: ["name": "firewall", "action": "restart"])
            showBanner("Curfew \(startTime)–\(stopTime) set for \(device.name)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func blockSiteDomain(_ domain: String) async {
        let clean = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return }
        do {
            let cur = try await client.uciGet(config: "adblock-fast")
            let cfg = cur["config"] as? [String: Any] ?? [:]
            var list: [String] = []
            if let arr = cfg["blocked_domain"] as? [String] { list = arr }
            else if let single = cfg["blocked_domain"] as? String { list = [single] }
            if !list.contains(clean) { list.append(clean) }
            try await client.uciSet(config: "adblock-fast", section: "config", values: ["blocked_domain": list])
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
            showBanner("Blocked \(clean)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Firewall & Port Forwarding

    func loadPortForwards() async {
        guard let fw = try? await client.uciGet(config: "firewall") else { return }
        portForwards = fw.compactMap { (sec, val) -> PortForwardRule? in
            guard let r = val as? [String: Any], (r[".type"] as? String) == "redirect" else { return nil }
            return PortForwardRule(
                section: sec,
                name: r["name"] as? String ?? sec,
                proto: r["proto"] as? String ?? "tcp udp",
                srcDport: r["src_dport"] as? String ?? "",
                destIP: r["dest_ip"] as? String ?? "",
                destPort: r["dest_port"] as? String ?? "",
                enabled: (r["enabled"] as? String ?? "1") != "0"
            )
        }.sorted { $0.name < $1.name }
    }

    func addPortForward(name: String, proto: String, extPort: String, destIP: String, intPort: String) async {
        do {
            _ = try await client.uciAdd(config: "firewall", type: "redirect", values: [
                "name": name.isEmpty ? "Port \(extPort)" : name,
                "src": "wan",
                "dest": "lan",
                "proto": proto,
                "src_dport": extPort,
                "dest_ip": destIP,
                "dest_port": intPort.isEmpty ? extPort : intPort,
                "target": "DNAT"
            ])
            try await client.uciCommit(config: "firewall")
            _ = try? await client.call(object: "rc", method: "init", params: ["name": "firewall", "action": "restart"])
            showBanner("Added port forward :\(extPort) → \(destIP)")
            await loadPortForwards()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deletePortForward(_ rule: PortForwardRule) async {
        do {
            try await client.uciDelete(config: "firewall", section: rule.section)
            try await client.uciCommit(config: "firewall")
            _ = try? await client.call(object: "rc", method: "init", params: ["name": "firewall", "action": "restart"])
            await loadPortForwards()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Static Configs (SQM, Wi-Fi, Guest Wi-Fi, AdBlock, DoH, LEDs, Health Check)

    func refreshAllStaticConfigs() async {
        async let s: () = loadSQM()
        async let w: () = loadWiFi()
        async let d: () = loadAdBlockDoH()
        _ = await (s, w, d)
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
                sqmConfig.ingressECN = eth["ingress_ecn"] as? String ?? "ECN"
                sqmConfig.egressECN = eth["egress_ecn"] as? String ?? "NOECN"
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
                "eqdisc_opts": sqmConfig.eqdiscOpts,
                "ingress_ecn": sqmConfig.ingressECN,
                "egress_ecn": sqmConfig.egressECN
            ])
            try await client.uciCommit(config: "sqm")
            _ = try? await client.call(object: "rc", method: "init", params: ["name": "sqm", "action": "restart"])
            showBanner("SQM CAKE saved & restarted")
            await loadSQM()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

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
            let dlMbps = Double(dlData.count) * 8.0 / max(0.1, Date().timeIntervalSince(dlStart)) / 1_000_000.0
            speedTestResult = String(format: "Down: %.1f Mbps • Testing upload...", dlMbps)

            var ulReq = URLRequest(url: ulURL)
            ulReq.httpMethod = "POST"
            let payload = Data(repeating: 0x41, count: 4_000_000)
            let ulStart = Date()
            _ = try await testSession.upload(for: ulReq, from: payload)
            let ulMbps = Double(payload.count) * 8.0 / max(0.1, Date().timeIntervalSince(ulStart)) / 1_000_000.0
            speedTestResult = String(format: "Down: %.1f Mbps  •  Up: %.1f Mbps", dlMbps, ulMbps)
        } catch {
            speedTestResult = "Speed test failed: \(error.localizedDescription)"
        }
    }

    func loadWiFi() async {
        guard let values = try? await client.uciGet(config: "wireless") else { return }
        func mapBand(_ rKey: String, _ iKey: String, _ label: String, prevCount: Int) -> WiFiConfig {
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
                txpower: r["txpower"] as? String ?? "",
                wmm: (i["wmm"] as? String ?? "1") == "1",
                disassocLowAck: (i["disassoc_low_ack"] as? String ?? "0") == "1",
                disabled: (i["disabled"] as? String ?? "0") == "1",
                clientCount: prevCount
            )
        }
        wifi2G = mapBand("radio0", "default_radio0", "2.4 GHz", prevCount: wifi2G.clientCount)
        wifi5G = mapBand("radio1", "default_radio1", "5 GHz", prevCount: wifi5G.clientCount)
    }

    func saveWiFi(_ cfg: WiFiConfig) async {
        do {
            var rVals: [String: Any] = ["channel": cfg.channel, "htmode": cfg.htmode]
            if !cfg.country.isEmpty { rVals["country"] = cfg.country }
            if !cfg.txpower.isEmpty { rVals["txpower"] = cfg.txpower }
            try await client.uciSet(config: "wireless", section: cfg.radioSection, values: rVals)
            try await client.uciSet(config: "wireless", section: cfg.ifaceSection, values: [
                "ssid": cfg.ssid,
                "key": cfg.key,
                "encryption": cfg.encryption,
                "wmm": cfg.wmm ? "1" : "0",
                "disassoc_low_ack": cfg.disassocLowAck ? "1" : "0",
                "disabled": cfg.disabled ? "1" : "0"
            ])
            try await client.uciCommit(config: "wireless")
            _ = try? await client.execWhitelisted(command: "/sbin/wifi", params: ["reload"])
            showBanner("\(cfg.bandLabel) Wi-Fi saved & reloading")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createGuestWiFi(ssid: String, password: String) async {
        do {
            _ = try await client.uciAdd(config: "wireless", type: "wifi-iface", values: [
                "device": "radio0",
                "mode": "ap",
                "network": "lan",
                "ssid": ssid,
                "encryption": "psk2",
                "key": password,
                "isolate": "1",
                "wmm": "1"
            ])
            try await client.uciCommit(config: "wireless")
            _ = try? await client.execWhitelisted(command: "/sbin/wifi", params: ["reload"])
            showBanner("Guest Wi-Fi '\(ssid)' created (isolated)")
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
                            if ch > 0 { entries.append(WiFiScanEntry(ssid: ssid, channel: ch, signalDbm: sig, band: band)) }
                        }
                    }
                }
            }
        }
        scanResults = entries.sorted { $0.signalDbm > $1.signalDbm }
    }

    func loadAdBlockDoH() async {
        if let ab = try? await client.call(object: "luci.adblock-fast", method: "getInitStatus", params: ["name": "adblock-fast"]),
           let info = ab["adblock-fast"] as? [String: Any] {
            dnsState.adblockInstalled = true
            dnsState.adblockEnabled = info["enabled"] as? Bool ?? false
            dnsState.adblockRunning = info["running"] as? Bool ?? false
            dnsState.adblockVersion = info["version"] as? String ?? ""
            dnsState.blockedDomainCount = info["entries"] as? Int ?? 0
            dnsState.adblockStatusText = info["stats"] as? String ?? ""
        }
        if let abUci = try? await client.uciGet(config: "adblock-fast") {
            if let cfg = abUci["config"] as? [String: Any] {
                dnsState.adblockForceDNS = (cfg["force_dns"] as? String ?? "0") == "1"
                dnsState.adblockDNSService = cfg["dns"] as? String ?? "dnsmasq.servers"
                if let arr = cfg["allowed_domain"] as? [String] { dnsState.allowedDomains = arr }
                else if let s = cfg["allowed_domain"] as? String { dnsState.allowedDomains = [s] }
                else { dnsState.allowedDomains = [] }

                if let arr = cfg["blocked_domain"] as? [String] { dnsState.blockedDomains = arr }
                else if let s = cfg["blocked_domain"] as? String { dnsState.blockedDomains = [s] }
                else { dnsState.blockedDomains = [] }
            }
            var lists: [AdBlockListItem] = []
            for (sec, val) in abUci {
                guard let m = val as? [String: Any], (m[".type"] as? String) == "file_url" else { continue }
                lists.append(AdBlockListItem(
                    section: sec,
                    name: m["name"] as? String ?? sec,
                    url: m["url"] as? String ?? "",
                    action: m["action"] as? String ?? "block",
                    enabled: (m["enabled"] as? String ?? "1") != "0"
                ))
            }
            dnsState.blocklists = lists.sorted {
                if $0.enabled != $1.enabled { return $0.enabled }
                return $0.name < $1.name
            }
        }

        if let doh = try? await client.call(object: "luci.https-dns-proxy", method: "getInitStatus", params: ["name": "https-dns-proxy"]),
           let info = doh["https-dns-proxy"] as? [String: Any] {
            dnsState.dohInstalled = true
            dnsState.dohEnabled = info["enabled"] as? Bool ?? false
            dnsState.dohRunning = info["running"] as? Bool ?? false
            dnsState.dohVersion = info["version"] as? String ?? ""
        }
        if let dohUci = try? await client.uciGet(config: "https-dns-proxy") {
            if let cfg = dohUci["config"] as? [String: Any] {
                dnsState.dohForceDNS = (cfg["force_dns"] as? String ?? "0") == "1"
                dnsState.dohIPv4Only = (cfg["force_ip_family"] as? String ?? "4") == "4"
            }
            var insts: [DoHInstanceItem] = []
            for (sec, val) in dohUci {
                guard let m = val as? [String: Any], (m[".type"] as? String) == "https-dns-proxy" else { continue }
                insts.append(DoHInstanceItem(
                    section: sec,
                    resolverURL: m["resolver_url"] as? String ?? "",
                    bootstrapDNS: m["bootstrap_dns"] as? String ?? "",
                    listenPort: m["listen_port"] as? String ?? "5053"
                ))
            }
            dnsState.dohInstances = insts.sorted { $0.listenPort < $1.listenPort }
            dnsState.dohResolver = insts.first?.resolverURL ?? ""
        }
    }

    func toggleAdBlockList(_ item: AdBlockListItem, enabled: Bool) async {
        do {
            try await client.uciSet(config: "adblock-fast", section: item.section, values: ["enabled": enabled ? "1" : "0"])
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
            showBanner("\(item.name) \(enabled ? "enabled" : "disabled")")
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func addAdBlockList(name: String, url: String) async {
        do {
            _ = try await client.uciAdd(config: "adblock-fast", type: "file_url", values: [
                "name": name, "url": url, "action": "block", "enabled": "1"
            ])
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
            showBanner("Added blocklist \(name)")
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteAdBlockList(_ item: AdBlockListItem) async {
        do {
            try await client.uciDelete(config: "adblock-fast", section: item.section)
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
            showBanner("Removed \(item.name)")
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func setAdBlockForceDNS(_ enabled: Bool) async {
        do {
            try await client.uciSet(config: "adblock-fast", section: "config", values: ["force_dns": enabled ? "1" : "0"])
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "restart"])
            dnsState.adblockForceDNS = enabled
            showBanner("AdBlock Force DNS \(enabled ? "ON" : "OFF")")
        } catch { errorMessage = error.localizedDescription }
    }

    func removeAllowedDomain(_ domain: String) async {
        do {
            let updated = dnsState.allowedDomains.filter { $0 != domain }
            try await client.uciSet(config: "adblock-fast", section: "config", values: ["allowed_domain": updated])
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func removeBlockedDomain(_ domain: String) async {
        do {
            let updated = dnsState.blockedDomains.filter { $0 != domain }
            try await client.uciSet(config: "adblock-fast", section: "config", values: ["blocked_domain": updated])
            try await client.uciCommit(config: "adblock-fast")
            _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func addDoHInstance(resolverURL: String, bootstrapDNS: String) async {
        let nextPort = String(5053 + dnsState.dohInstances.count)
        do {
            _ = try await client.uciAdd(config: "https-dns-proxy", type: "https-dns-proxy", values: [
                "resolver_url": resolverURL,
                "bootstrap_dns": bootstrapDNS,
                "listen_port": nextPort
            ])
            try await client.uciCommit(config: "https-dns-proxy")
            _ = try? await client.call(object: "luci.https-dns-proxy", method: "setInitAction", params: ["name": "https-dns-proxy", "action": "restart"])
            showBanner("Added DoH resolver on :\(nextPort)")
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteDoHInstance(_ item: DoHInstanceItem) async {
        do {
            try await client.uciDelete(config: "https-dns-proxy", section: item.section)
            try await client.uciCommit(config: "https-dns-proxy")
            _ = try? await client.call(object: "luci.https-dns-proxy", method: "setInitAction", params: ["name": "https-dns-proxy", "action": "restart"])
            showBanner("Removed DoH resolver")
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func setDoHOptions(forceDNS: Bool, ipv4Only: Bool) async {
        do {
            try await client.uciSet(config: "https-dns-proxy", section: "config", values: [
                "force_dns": forceDNS ? "1" : "0",
                "force_ip_family": ipv4Only ? "4" : "auto"
            ])
            try await client.uciCommit(config: "https-dns-proxy")
            _ = try? await client.call(object: "luci.https-dns-proxy", method: "setInitAction", params: ["name": "https-dns-proxy", "action": "restart"])
            dnsState.dohForceDNS = forceDNS
            dnsState.dohIPv4Only = ipv4Only
            showBanner("DoH settings saved")
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: - Static Leases, WAN DNS Editor & Process Monitor

    func loadStaticLeases() async {
        guard let dhcp = try? await client.uciGet(config: "dhcp") else { return }
        staticLeases = dhcp.compactMap { (sec, val) -> StaticLeaseItem? in
            guard let h = val as? [String: Any], (h[".type"] as? String) == "host" else { return nil }
            return StaticLeaseItem(
                section: sec,
                name: h["name"] as? String ?? sec,
                mac: (h["mac"] as? String ?? "").uppercased(),
                ip: h["ip"] as? String ?? ""
            )
        }.sorted { $0.name < $1.name }
    }

    func addStaticLease(name: String, mac: String, ip: String) async {
        await upsertStaticHost(mac: mac, ip: ip, name: name)
        showBanner("Saved static lease \(name)")
        await loadStaticLeases()
    }

    func deleteStaticLease(_ item: StaticLeaseItem) async {
        do {
            try await client.uciDelete(config: "dhcp", section: item.section)
            try await client.uciCommit(config: "dhcp")
            _ = try? await client.call(object: "rc", method: "init", params: ["name": "dnsmasq", "action": "restart"])
            await loadStaticLeases()
        } catch { errorMessage = error.localizedDescription }
    }

    func loadWanDNSConfig() async {
        guard let net = try? await client.uciGet(config: "network"),
              let wan = net["wan"] as? [String: Any] else { return }
        wanPeerDNS = (wan["peerdns"] as? String ?? "1") != "0"
        if let arr = wan["dns"] as? [String] { wanCustomDNS = arr.joined(separator: " ") }
        else if let s = wan["dns"] as? String { wanCustomDNS = s }
        else { wanCustomDNS = "" }
    }

    func saveWanDNSConfig() async {
        let servers = wanCustomDNS.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init).filter { !$0.isEmpty }
        do {
            try await client.uciSet(config: "network", section: "wan", values: [
                "peerdns": wanPeerDNS ? "1" : "0",
                "dns": servers
            ])
            try await client.uciCommit(config: "network")
            _ = try? await client.execWhitelisted(command: "/sbin/ifup", params: ["wan"])
            showBanner("WAN DNS updated")
        } catch { errorMessage = error.localizedDescription }
    }

    func loadProcesses() async {
        guard let res = try? await client.call(object: "luci", method: "getProcessList"),
              let list = res["result"] as? [[String: Any]] else { return }
        processes = list.compactMap { item in
            let pid = Int(item["PID"] as? String ?? "") ?? (item["PID"] as? Int ?? 0)
            guard pid > 0 else { return nil }
            let cmd = item["COMMAND"] as? String ?? ""
            let user = item["USER"] as? String ?? ""
            let cpu = Double((item["%CPU"] as? String ?? "0").replacingOccurrences(of: "%", with: "")) ?? 0
            let mem = Double((item["%MEM"] as? String ?? "0").replacingOccurrences(of: "%", with: "")) ?? 0
            return RouterProcessItem(pid: pid, user: user, command: cmd, cpuPercent: cpu, memPercent: mem)
        }.sorted { $0.cpuPercent > $1.cpuPercent }
    }

    func toggleAdBlock(enable: Bool) async {
        do {
            try await client.uciSet(config: "adblock-fast", section: "config", values: ["enabled": enable ? "1" : "0"])
            try await client.uciCommit(config: "adblock-fast")
            _ = try await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": enable ? "start" : "stop"])
            showBanner(enable ? "AdBlock-Fast started" : "AdBlock-Fast stopped")
            await loadAdBlockDoH()
        } catch { errorMessage = error.localizedDescription }
    }

    func pauseAdBlock() async {
        _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "pause"])
        showBanner("AdBlock-Fast paused")
        await loadAdBlockDoH()
    }

    func reloadAdBlock() async {
        _ = try? await client.call(object: "luci.adblock-fast", method: "setInitAction", params: ["name": "adblock-fast", "action": "reload"])
        showBanner("AdBlock-Fast reloading...")
        await loadAdBlockDoH()
    }

    func toggleDoH(enable: Bool) async {
        _ = try? await client.call(object: "luci.https-dns-proxy", method: "setInitAction", params: ["name": "https-dns-proxy", "action": enable ? "start" : "stop"])
        showBanner(enable ? "DoH started" : "DoH stopped")
        await loadAdBlockDoH()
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
        } catch { errorMessage = error.localizedDescription }
    }

    func computeHealthCheck() -> (score: Int, items: [HealthCheckItem]) {
        let checks: [HealthCheckItem] = [
            HealthCheckItem(title: "SQM CAKE Bufferbloat Protection", passed: sqmRunning, detail: sqmRunning ? "Active (\(sqmConfig.downloadKbps)/\(sqmConfig.uploadKbps) kbit/s)" : "Disabled"),
            HealthCheckItem(title: "Encrypted DNS (DoH)", passed: dnsState.dohRunning, detail: dnsState.dohRunning ? "Cloudflare DoH active" : "Not running"),
            HealthCheckItem(title: "Network Ad Blocking", passed: dnsState.adblockRunning, detail: dnsState.adblockRunning ? "\(dnsState.blockedDomainCount) domains blocked" : "Inactive"),
            HealthCheckItem(title: "Wi-Fi WMM Enabled (2.4G & 5G)", passed: wifi2G.wmm && wifi5G.wmm, detail: (wifi2G.wmm && wifi5G.wmm) ? "802.11n/ac aggregation active" : "WMM disabled on a radio"),
            HealthCheckItem(title: "Low DNS Latency (< 25 ms)", passed: dnsState.dohLatencyMs > 0 && dnsState.dohLatencyMs < 25, detail: String(format: "%.1f ms", dnsState.dohLatencyMs)),
            HealthCheckItem(title: "Healthy RAM Headroom (< 80%)", passed: metrics.memUsedPercent < 80, detail: String(format: "%.0f%% used", metrics.memUsedPercent)),
            HealthCheckItem(title: "Overlay Flash Headroom (> 3 MB)", passed: metrics.overlayFreeMB > 3, detail: String(format: "%.1f MB free", metrics.overlayFreeMB)),
            HealthCheckItem(title: "Low CPU Load (< \(metrics.cpuCores).0)", passed: metrics.load1m < Double(metrics.cpuCores), detail: String(format: "%.2f (1m)", metrics.load1m))
        ]
        let passed = checks.filter(\.passed).count
        let score = Int(Double(passed) / Double(checks.count) * 100.0)
        return (score, checks)
    }

    // MARK: - LEDs, Packages, Services, UCI, Quick Actions, Diagnostics, Logs

    func loadLEDs() async {
        guard let res = try? await client.call(object: "luci", method: "getLEDs") else { return }
        leds = res.compactMap { (name, val) -> RouterLEDItem? in
            guard let info = val as? [String: Any] else { return nil }
            return RouterLEDItem(
                name: name,
                brightness: info["brightness"] as? Int ?? 0,
                maxBrightness: info["max_brightness"] as? Int ?? 255
            )
        }.sorted { $0.name < $1.name }
    }

    func loadInstalledPackages() async {
        isLoadingPackages = true
        defer { isLoadingPackages = false }
        if let res = try? await client.call(object: "rpc-sys", method: "packagelist", params: ["all": true]),
           let pkgs = res["packages"] as? [String: String] {
            packages = pkgs.map { ApkPackage(name: $0.key, version: $0.value) }.sorted { $0.name < $1.name }
        }
    }

    func runPackageAction(action: String, packageName: String? = nil) async {
        isLoadingPackages = true
        defer { isLoadingPackages = false }
        var args = [action]
        if let pkg = packageName?.trimmingCharacters(in: .whitespacesAndNewlines), !pkg.isEmpty { args.append(pkg) }
        do {
            let out = try await client.execWhitelisted(command: "/usr/libexec/package-manager-call", params: args)
            pkgActionOutput = out.isEmpty ? "Completed: \(args.joined(separator: " "))" : out
            showBanner("Package \(action) completed")
            await loadInstalledPackages()
        } catch { pkgActionOutput = error.localizedDescription }
    }

    func loadServices() async {
        guard let res = try? await client.call(object: "rc", method: "list") else { return }
        services = res.compactMap { (name, val) -> RouterServiceItem? in
            guard let info = val as? [String: Any] else { return nil }
            return RouterServiceItem(name: name, enabled: info["enabled"] as? Bool ?? false, running: info["running"] as? Bool ?? false)
        }.sorted { $0.name < $1.name }
    }

    func controlService(_ name: String, action: String) async {
        _ = try? await client.call(object: "rc", method: "init", params: ["name": name, "action": action])
        showBanner("\(name): \(action)")
        await loadServices()
    }

    func loadUCIConfig(_ configName: String) async {
        guard let dict = try? await client.uciGet(config: configName) else { return }
        uciSections = dict.compactMap { (secName, val) -> UCISectionItem? in
            guard let map = val as? [String: Any] else { return nil }
            var opts: [String: String] = [:]
            for (k, v) in map where !k.hasPrefix(".") { opts[k] = "\(v)" }
            return UCISectionItem(packageName: configName, sectionName: secName, sectionType: map[".type"] as? String ?? "section", options: opts)
        }.sorted { $0.sectionName < $1.sectionName }
    }

    func saveUCIOption(config: String, section: String, key: String, value: String) async {
        do {
            try await client.uciSet(config: config, section: section, values: [key: value])
            try await client.uciApplyWithRollback()
            showBanner("Saved \(config).\(section).\(key)")
            await loadUCIConfig(config)
        } catch { errorMessage = error.localizedDescription }
    }

    func reloadWiFi() async {
        _ = try? await client.execWhitelisted(command: "/sbin/wifi", params: ["reload"])
        showBanner("Wi-Fi reloading...")
    }

    func restartWAN() async {
        _ = try? await client.execWhitelisted(command: "/sbin/ifup", params: ["wan"])
        showBanner("WAN restarted")
    }

    func flushDNS() async {
        _ = try? await client.call(object: "rc", method: "init", params: ["name": "dnsmasq", "action": "restart"])
        showBanner("DNS cache flushed")
    }

    func rebootRouter() async {
        _ = try? await client.call(object: "rpc-sys", method: "reboot")
        showBanner("Router rebooting...")
    }

    func runPing(host: String) async {
        isRunningDiag = true; defer { isRunningDiag = false }
        diagOutput = (try? await client.execWhitelisted(command: "/bin/ping", params: ["-c", "4", host])) ?? "Failed"
    }

    func runNslookup(host: String) async {
        isRunningDiag = true; defer { isRunningDiag = false }
        diagOutput = (try? await client.execWhitelisted(command: "/usr/bin/nslookup", params: [host])) ?? "Failed"
    }

    func runTraceroute(host: String) async {
        isRunningDiag = true; defer { isRunningDiag = false }
        diagOutput = (try? await client.execWhitelisted(command: "/bin/traceroute", params: ["-m", "15", host])) ?? "Failed"
    }

    func refreshKernelLogs() async {
        if let out = try? await client.execWhitelisted(command: "/bin/dmesg", params: ["-r"]) {
            kernelLogs = out.split(separator: "\n").suffix(120).joined(separator: "\n")
        }
    }
}
