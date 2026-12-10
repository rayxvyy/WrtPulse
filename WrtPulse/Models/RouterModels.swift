import Foundation

// MARK: - Router Profile & Connection State

struct RouterProfile: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String = ""
    var lanHost: String = ""
    var tailscaleHost: String = ""
    var useHTTPS: Bool = false
    var username: String = "root"
    var pollingIntervalSeconds: Double = 3.0
    var requireFaceID: Bool = false

    var isConfigured: Bool {
        !lanHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !tailscaleHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum ConnectionRoute: String {
    case lan = "LAN"
    case tailscale = "Tailscale"
    case disconnected = "Offline"
}

// MARK: - System & Traffic Metrics

struct SystemMetrics {
    var hostname: String = ""
    var model: String = ""
    var openwrtVersion: String = ""
    var uptimeSeconds: Int = 0
    var load1m: Double = 0
    var load5m: Double = 0
    var load15m: Double = 0
    var memTotalBytes: Int64 = 0
    var memAvailableBytes: Int64 = 0
    var overlayTotalBytes: Int64 = 0
    var overlayAvailBytes: Int64 = 0
    var wanIP: String = ""
    var activeDnsServers: [String] = []

    var primaryDnsTarget: String? {
        activeDnsServers.first
    }

    var memUsedPercent: Double {
        guard memTotalBytes > 0 else { return 0 }
        return Double(memTotalBytes - memAvailableBytes) / Double(memTotalBytes) * 100.0
    }

    var overlayFreeMB: Double {
        Double(overlayAvailBytes) / (1024.0 * 1024.0)
    }

    var formattedUptime: String {
        guard uptimeSeconds > 0 else { return "—" }
        let days = uptimeSeconds / 86400
        let hours = (uptimeSeconds % 86400) / 3600
        let mins = (uptimeSeconds % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h \(mins)m" }
        return "\(hours)h \(mins)m"
    }
}

struct TrafficPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMs: Double
}

// MARK: - Connected Devices & Per-Device Usage

struct ClientDevice: Identifiable, Hashable {
    var id: String { mac.lowercased() }
    var name: String
    var ip: String
    var mac: String
    var band: String // "2.4 GHz", "5 GHz", or "LAN / Idle"
    var signalDbm: Int?
    var bitrateMbps: Double?
    var downloadKbps: Double = 0
    var uploadKbps: Double = 0
    var totalMB: Double = 0
    var isBlocked: Bool = false
}

// MARK: - Wi-Fi & Channel Scanner

struct WiFiConfig: Equatable {
    var radioSection: String
    var ifaceSection: String
    var bandLabel: String
    var ssid: String = ""
    var key: String = ""
    var channel: String = "auto"
    var htmode: String = "HT20"
    var encryption: String = "psk2"
    var country: String = ""
    var wmm: Bool = true
    var disassocLowAck: Bool = false
}

struct WiFiScanEntry: Identifiable {
    let id = UUID()
    let ssid: String
    let channel: Int
    let signalDbm: Int
    let band: String
}

// MARK: - SQM CAKE

struct SQMConfig: Equatable {
    var section: String = "eth1"
    var enabled: Bool = false
    var interface: String = "wan"
    var downloadKbps: Int = 0
    var uploadKbps: Int = 0
    var qdisc: String = "cake"
    var script: String = "piece_of_cake.qos"
    var linklayer: String = "ethernet"
    var iqdiscOpts: String = ""
    var eqdiscOpts: String = ""
    var overhead: Int = 44
}

// MARK: - DNS-over-HTTPS & AdBlock-Fast (Native dnsmasq.metrics + uBus)

struct DNSStatPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let forwardedDelta: Int
    let localDelta: Int
}

struct AdBlockDoHState {
    var adblockInstalled: Bool = false
    var adblockEnabled: Bool = false
    var adblockRunning: Bool = false
    var adblockVersion: String = ""
    var blockedDomainCount: Int = 0
    var adblockStatusText: String = ""

    var dohInstalled: Bool = false
    var dohEnabled: Bool = false
    var dohRunning: Bool = false
    var dohVersion: String = ""
    var dohResolver: String = ""
    var dohLatencyMs: Double = 0

    var totalForwarded: Int = 0
    var totalLocalAnswered: Int = 0
    var cacheInserted: Int = 0
    var activeLeases: Int = 0

    var localAnswerPercent: Double {
        let total = totalForwarded + totalLocalAnswered
        guard total > 0 else { return 0 }
        return Double(totalLocalAnswered) / Double(total) * 100.0
    }
}

// MARK: - OpenWrt 25.12 APK Package Manager, Services & UCI

struct ApkPackage: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let version: String
}

struct RouterServiceItem: Identifiable {
    var id: String { name }
    let name: String
    let enabled: Bool
    let running: Bool
}

struct UCISectionItem: Identifiable {
    var id: String { "\(packageName).\(sectionName)" }
    let packageName: String
    let sectionName: String
    let sectionType: String
    var options: [String: String]
}
