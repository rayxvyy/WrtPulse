package com.local.wrtpulse

import java.util.UUID

data class RouterProfile(
    val id: String = UUID.randomUUID().toString(),
    val name: String = "",
    val lanHost: String = "192.168.1.1",
    val tailscaleHost: String = "",
    val useHttps: Boolean = false,
    val username: String = "root",
    val refreshSeconds: Int = 3,
    val autoRefresh: Boolean = true,
    val requireBiometric: Boolean = false,
    val appearance: String = "dark"
) {
    val displayName: String get() = name.trim().ifEmpty { lanHost.ifEmpty { tailscaleHost } }
}

data class TrafficSample(
    val downloadMbps: Double,
    val uploadMbps: Double,
    val pingMs: Double,
    val cpuPercent: Double,
    val memoryPercent: Double,
    val tcp: Int,
    val udp: Int,
    val other: Int,
    val timestamp: Long = System.currentTimeMillis()
)

data class RouterDevice(
    val name: String,
    val ip: String,
    val mac: String,
    val vendor: String,
    val band: String,
    val ssid: String,
    val interfaceName: String,
    val online: Boolean,
    val signalDbm: Int?,
    val downloadKbps: Double,
    val uploadKbps: Double,
    val connections: Int,
    val blocked: Boolean,
    val staticIp: Boolean
)

data class InterfaceTraffic(
    val name: String,
    val isUp: Boolean,
    val rxBytes: Long,
    val txBytes: Long,
    val downloadMbps: Double,
    val uploadMbps: Double
)

data class ActiveFlow(
    val protocol: String,
    val source: String,
    val destination: String,
    val bytes: Long
)

data class RouterSnapshot(
    val hostName: String = "",
    val model: String = "",
    val processor: String = "",
    val firmware: String = "",
    val kernel: String = "",
    val uptime: Long = 0,
    val load1: Double = 0.0,
    val load5: Double = 0.0,
    val load15: Double = 0.0,
    val cpuCores: Int = 4,
    val memoryTotal: Long = 0,
    val memoryAvailable: Long = 0,
    val overlayTotal: Long = 0,
    val overlayAvailable: Long = 0,
    val wanIp: String = "",
    val lanIp: String = "",
    val dnsServers: List<String> = emptyList(),
    val dnsLatencyMs: Double = 0.0,
    val connectionCount: Int = 0,
    val maxConnections: Int = 16384,
    val interfaces: List<InterfaceTraffic> = emptyList(),
    val devices: List<RouterDevice> = emptyList(),
    val topFlows: List<ActiveFlow> = emptyList(),
    val history: List<TrafficSample> = emptyList(),
    val route: String = "Offline",
    val sqmEnabled: Boolean = false,
    val sqmRunning: Boolean = false,
    val wifiWmmEnabled: Boolean = false,
    val adblockInstalled: Boolean = false,
    val adblockRunning: Boolean = false,
    val blockedDomainCount: Int = 0,
    val dohInstalled: Boolean = false,
    val dohRunning: Boolean = false,
    val error: String? = null,
    val banner: String? = null
) {
    val cpuPercent: Double get() = (load1 / cpuCores.coerceAtLeast(1) * 100).coerceIn(0.0, 100.0)
    val memoryPercent: Double get() = if (memoryTotal > 0) ((memoryTotal - memoryAvailable).coerceAtLeast(0) * 100.0 / memoryTotal) else 0.0
    val overlayFreeMb: Double get() = overlayAvailable / 1048576.0
    val uptimeText: String get() {
        if (uptime <= 0) return "—"
        val days = uptime / 86400
        val hours = uptime % 86400 / 3600
        val minutes = uptime % 3600 / 60
        val seconds = uptime % 60
        return if (days > 0) "${days}d ${hours}h ${minutes}m" else "${hours}h ${minutes}m ${seconds}s"
    }
}

enum class AppTab(val label: String) {
    OVERVIEW("Overview"), REALTIME("Realtime"), DEVICES("Devices"), SERVICES("Services"), SETTINGS("Settings")
}

fun macVendor(mac: String): String {
    val clean = mac.uppercase().replace(":", "").replace("-", "")
    if (clean.length < 6) return "Unknown"
    val first = clean.take(2).toIntOrNull(16) ?: return "Unknown"
    if (first and 2 != 0) return "Private MAC"
    return when (clean.take(6)) {
        "9CF387", "C4C17D", "A483E7", "F01898", "3C22FB", "DC2B2A", "286AB8", "001CB3" -> "Apple"
        "E4029B", "3C970E", "A44CC8", "8C8D28" -> "Intel"
        "64CC2E", "28E31F", "F8A45F", "50642B" -> "Xiaomi"
        "F48CEB" -> "D-Link"
        "B827EB" -> "Raspberry Pi"
        "DC4A3E" -> "HP"
        "001A11", "3C5AB4", "F4F5D8" -> "Google"
        "BC1485", "5C3C27", "D022BE" -> "Samsung"
        else -> "Network Device"
    }
}
