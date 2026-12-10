import Foundation

// MARK: - Multi-Router Profile & Connection

struct RouterProfile: Codable, Equatable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var lanHost: String = ""
    var tailscaleHost: String = ""
    var useHTTPS: Bool = false
    var username: String = "root"
    var pollingIntervalSeconds: Double = 3.0
    var autoRefresh: Bool = true
    var requireFaceID: Bool = false
    var appearance: String = "dark" // "system", "dark", "light"

    var isConfigured: Bool {
        !lanHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !tailscaleHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (lanHost.isEmpty ? tailscaleHost : lanHost) : trimmed
    }
}

enum ConnectionRoute: String {
    case lan = "LAN"
    case tailscale = "Tailscale"
    case disconnected = "Offline"
}

enum AppTab: Int, CaseIterable, Identifiable {
    case overview = 0
    case realtime = 1
    case devices = 2
    case services = 3
    case settings = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .realtime: return "Realtime"
        case .devices: return "Devices"
        case .services: return "Services"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .overview: return "info.circle"
        case .realtime: return "waveform.path.ecg"
        case .devices: return "laptopcomputer.and.iphone"
        case .services: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
    }
}

// MARK: - System, Storage & Interface Metrics

struct SystemMetrics {
    var hostname: String = ""
    var model: String = ""
    var processor: String = ""
    var kernel: String = ""
    var openwrtVersion: String = ""
    var uptimeSeconds: Int = 0
    var load1m: Double = 0
    var load5m: Double = 0
    var load15m: Double = 0
    var cpuCores: Int = 4
    var memTotalBytes: Int64 = 0
    var memAvailableBytes: Int64 = 0
    var overlayTotalBytes: Int64 = 0
    var overlayAvailBytes: Int64 = 0
    var tmpTotalBytes: Int64 = 0
    var tmpAvailBytes: Int64 = 0
    var wanIP: String = ""
    var lanIP: String = ""
    var activeDnsServers: [String] = []
    var totalConnections: Int = 0
    var maxConnections: Int = 16384

    var primaryDnsTarget: String? { activeDnsServers.first }

    var cpuUsagePercent: Double {
        min(100.0, (load1m / Double(max(1, cpuCores))) * 100.0)
    }

    var memUsedBytes: Int64 { max(0, memTotalBytes - memAvailableBytes) }
    var memUsedMB: Double { Double(memUsedBytes) / (1024.0 * 1024.0) }
    var memTotalMB: Double { Double(memTotalBytes) / (1024.0 * 1024.0) }

    var memUsedPercent: Double {
        guard memTotalBytes > 0 else { return 0 }
        return Double(memUsedBytes) / Double(memTotalBytes) * 100.0
    }

    var overlayUsedBytes: Int64 { max(0, overlayTotalBytes - overlayAvailBytes) }
    var overlayFreeMB: Double { Double(overlayAvailBytes) / (1024.0 * 1024.0) }
    var overlayTotalMB: Double { Double(overlayTotalBytes) / (1024.0 * 1024.0) }
    var overlayUsedPercent: Double {
        guard overlayTotalBytes > 0 else { return 0 }
        return Double(overlayUsedBytes) / Double(overlayTotalBytes) * 100.0
    }

    var tmpUsedBytes: Int64 { max(0, tmpTotalBytes - tmpAvailBytes) }
    var tmpFreeMB: Double { Double(tmpAvailBytes) / (1024.0 * 1024.0) }
    var tmpTotalMB: Double { Double(tmpTotalBytes) / (1024.0 * 1024.0) }
    var tmpUsedPercent: Double {
        guard tmpTotalBytes > 0 else { return 0 }
        return Double(tmpUsedBytes) / Double(tmpTotalBytes) * 100.0
    }

    var connectionPercent: Double {
        guard maxConnections > 0 else { return 0 }
        return Double(totalConnections) / Double(maxConnections) * 100.0
    }

    var formattedUptime: String {
        guard uptimeSeconds > 0 else { return "—" }
        let d = uptimeSeconds / 86400
        let h = (uptimeSeconds % 86400) / 3600
        let m = (uptimeSeconds % 3600) / 60
        let s = uptimeSeconds % 60
        if d > 0 { return "\(d)d \(h)h \(m)m" }
        return "\(h)h \(m)m \(s)s"
    }
}

struct InterfaceStat: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let up: Bool
    let rxBytes: Int64
    let txBytes: Int64
    var downloadMbps: Double = 0
    var uploadMbps: Double = 0

    var totalGB: Double { Double(rxBytes + txBytes) / (1024.0 * 1024.0 * 1024.0) }
    var rxMB: Double { Double(rxBytes) / (1024.0 * 1024.0) }
    var txMB: Double { Double(txBytes) / (1024.0 * 1024.0) }
}

// MARK: - Realtime Chart Points

struct TrafficPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMs: Double
}

struct ConnectionPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let tcp: Int
    let udp: Int
    let other: Int
}

struct SystemPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let cpuPercent: Double
    let memPercent: Double
    let load1m: Double
    let load5m: Double
    let load15m: Double
}

struct ActiveFlow: Identifiable {
    let id = UUID()
    let proto: String
    let src: String
    let dst: String
    let bytes: Int64

    var formattedSize: String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1.0 { return String(format: "%.1f MB", mb) }
        return String(format: "%.0f KB", Double(bytes) / 1024.0)
    }
}

// MARK: - Connected Devices

struct DeviceSpeedSample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let downloadKbps: Double
    let uploadKbps: Double
}

struct ClientDevice: Identifiable, Hashable {
    var id: String { mac.lowercased() }
    var name: String
    var ip: String
    var mac: String
    var vendor: String
    var band: String // "5 GHz", "2.4 GHz", "Wired / Offline"
    var ssid: String
    var ifname: String
    var isOnline: Bool
    var signalDbm: Int?
    var bitrateMbps: Double?
    var downloadKbps: Double = 0
    var uploadKbps: Double = 0
    var totalMB: Double = 0
    var connections: Int = 0
    var isBlocked: Bool = false
    var isStaticIP: Bool = false
}

// MARK: - Wi-Fi, SQM, DNS, Health Check, Firewall, Services, LEDs, Packages, UCI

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
    var txpower: String = ""
    var wmm: Bool = true
    var disassocLowAck: Bool = false
    var disabled: Bool = false
    var clientCount: Int = 0
}

struct WiFiScanEntry: Identifiable {
    let id = UUID()
    let ssid: String
    let channel: Int
    let signalDbm: Int
    let band: String
}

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
    var ingressECN: String = "ECN"
    var egressECN: String = "NOECN"
    var overhead: Int = 44
}

struct AdBlockListItem: Identifiable {
    var id: String { section }
    let section: String
    var name: String
    var url: String
    var action: String
    var enabled: Bool
}

struct DoHInstanceItem: Identifiable {
    var id: String { section }
    let section: String
    var resolverURL: String
    var bootstrapDNS: String
    var listenPort: String
}

struct AdBlockDoHState {
    var adblockInstalled: Bool = false
    var adblockEnabled: Bool = false
    var adblockRunning: Bool = false
    var adblockForceDNS: Bool = false
    var adblockDNSService: String = "dnsmasq.servers"
    var adblockVersion: String = ""
    var blockedDomainCount: Int = 0
    var adblockStatusText: String = ""
    var blocklists: [AdBlockListItem] = []
    var allowedDomains: [String] = []
    var blockedDomains: [String] = []

    var dohInstalled: Bool = false
    var dohEnabled: Bool = false
    var dohRunning: Bool = false
    var dohForceDNS: Bool = false
    var dohIPv4Only: Bool = true
    var dohVersion: String = ""
    var dohResolver: String = ""
    var dohInstances: [DoHInstanceItem] = []
    var dohLatencyMs: Double = 0
}

struct StaticLeaseItem: Identifiable {
    var id: String { section }
    let section: String
    let name: String
    let mac: String
    let ip: String
}

struct RouterProcessItem: Identifiable {
    var id: Int { pid }
    let pid: Int
    let user: String
    let command: String
    let cpuPercent: Double
    let memPercent: Double
}

struct PortForwardRule: Identifiable {
    var id: String { section }
    let section: String
    let name: String
    let proto: String
    let srcDport: String
    let destIP: String
    let destPort: String
    let enabled: Bool
}

struct HealthCheckItem: Identifiable {
    let id = UUID()
    let title: String
    let passed: Bool
    let detail: String
}

struct RouterLEDItem: Identifiable {
    var id: String { name }
    let name: String
    let brightness: Int
    let maxBrightness: Int
}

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

// MARK: - Lightweight MAC Vendor Helper

enum MACVendorLookup {
    static func vendor(for mac: String) -> String {
        let clean = mac.uppercased().replacingOccurrences(of: ":", with: "")
        guard clean.count >= 6 else { return "Unknown" }
        // Check locally-administered (randomized/Private MAC) bit (bit 1 of first octet)
        if let firstByte = UInt8(clean.prefix(2), radix: 16), (firstByte & 0x02) != 0 {
            return "Private MAC"
        }
        let prefix = String(clean.prefix(6))
        let map: [String: String] = [
            "9CF387": "Apple", "C4C17D": "Apple", "A483E7": "Apple", "F01898": "Apple",
            "3C22FB": "Apple", "DC2B2A": "Apple", "286AB8": "Apple", "001CB3": "Apple",
            "E4029B": "Intel", "3C970E": "Intel", "A44CC8": "Intel", "8C8D28": "Intel",
            "64CC2E": "Xiaomi", "28E31F": "Xiaomi", "F8A45F": "Xiaomi", "50642B": "Xiaomi",
            "F48CEB": "D-Link", "B827EB": "Raspberry Pi", "DC4A3E": "HP",
            "001A11": "Google", "3C5AB4": "Google", "F4F5D8": "Google",
            "BC1485": "Samsung", "5C3C27": "Samsung", "D022BE": "Samsung"
        ]
        return map[prefix] ?? "Network Device"
    }
}
