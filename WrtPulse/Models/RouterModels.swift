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

// MARK: - System & Traffic Metrics (Zero Hardcoded Router Defaults)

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
    var overlayTotalKB: Int64 = 0
    var overlayUsedKB: Int64 = 0
    var overlayFreeKB: Int64 = 0

    var memUsedPercent: Double {
        guard memTotalBytes > 0 else { return 0 }
        return Double(memTotalBytes - memAvailableBytes) / Double(memTotalBytes) * 100.0
    }

    var overlayUsedPercent: Double {
        guard overlayTotalKB > 0 else { return 0 }
        return Double(overlayUsedKB) / Double(overlayTotalKB) * 100.0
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
    var band: String
    var signalDbm: Int?
    var bitrateMbps: Double?
    var rxBytesPerSec: Double = 0
    var txBytesPerSec: Double = 0
    var totalSessionBytes: Int64 = 0
    var isBlocked: Bool = false

    var downloadKbps: Double { (rxBytesPerSec * 8.0) / 1000.0 }
    var uploadKbps: Double { (txBytesPerSec * 8.0) / 1000.0 }
    var totalSessionMB: Double { Double(totalSessionBytes) / (1024.0 * 1024.0) }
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
    var iqdiscOpts: String = ""
    var eqdiscOpts: String = ""
    var overhead: Int = 44
}

struct SQMStats {
    var rawOutput: String = ""
}

// MARK: - DNS-over-HTTPS & AdBlock-Fast

struct DNSStatPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let totalQueries: Int
    let blockedQueries: Int
}

struct DomainCount: Identifiable {
    var id: String { domain }
    let domain: String
    let count: Int
}

struct AdBlockDoHState {
    var adblockEnabled: Bool = false
    var blockedDomainCount: Int = 0
    var dohRunning: Bool = false
    var dohResolver: String = ""
    var dohLatencyMs: Double = 0
    var dnsCacheSize: Int = 0
    var totalRecentQueries: Int = 0
    var totalRecentBlocked: Int = 0
    var cacheHitQueries: Int = 0
    var topBlockedDomains: [DomainCount] = []
    var pausedUntil: Date? = nil

    var blockPercent: Double {
        guard totalRecentQueries > 0 else { return 0 }
        return Double(totalRecentBlocked) / Double(totalRecentQueries) * 100.0
    }

    var cacheHitPercent: Double {
        guard totalRecentQueries > 0 else { return 0 }
        return Double(cacheHitQueries) / Double(totalRecentQueries) * 100.0
    }
}

// MARK: - OpenWrt 25.12 APK Package Manager & UCI Editor

struct ApkPackage: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let version: String
    let installed: Bool
}

struct UCISectionItem: Identifiable {
    var id: String { "\(packageName).\(sectionName)" }
    let packageName: String
    let sectionName: String
    let sectionType: String
    var options: [String: String]
}
