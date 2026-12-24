package com.local.wrtpulse

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

class RouterStore(application: Application) : AndroidViewModel(application) {
    private val preferences = application.getSharedPreferences("wrtpulse", 0)
    var profiles by mutableStateOf(loadProfiles())
        private set
    var activeProfileId by mutableStateOf(preferences.getString("active_profile", null))
        private set
    var activeTab by mutableStateOf(AppTab.OVERVIEW)
    var snapshot by mutableStateOf(RouterSnapshot())
        private set
    var selectedTrafficInterface by mutableStateOf("wan")
    var serviceStatus by mutableStateOf<JSONObject?>(null)
        private set
    var sqmConfig by mutableStateOf(JSONObject())
        private set
    var wifiConfig by mutableStateOf(JSONObject())
        private set
    var dnsConfig by mutableStateOf(JSONObject())
        private set
    var staticLeases by mutableStateOf<JSONObject?>(null)
        private set
    var portForwards by mutableStateOf<JSONObject?>(null)
        private set
    var packageList by mutableStateOf<JSONObject?>(null)
        private set
    var processList by mutableStateOf<JSONObject?>(null)
        private set
    var ledList by mutableStateOf<JSONObject?>(null)
        private set
    var uciSections by mutableStateOf<JSONObject?>(null)
        private set
    var diagnosticsOutput by mutableStateOf("")
        private set
    var diagnosticsRunning by mutableStateOf(false)
        private set
    var kernelLogs by mutableStateOf("")
        private set
    var busy by mutableStateOf(false)
        private set
    private var password = activeProfileId?.let(::loadPassword).orEmpty()
    private var client = UbusClient(activeProfile, password)
    private var polling: Job? = null
    private val previousBytes = mutableMapOf<String, Pair<Long, Long>>()
    private val previousStationBytes = mutableMapOf<String, Pair<Long, Long>>()
    private var isPolling = false

    val activeProfile: RouterProfile
        get() = profiles.firstOrNull { it.id == activeProfileId } ?: profiles.firstOrNull() ?: RouterProfile()
    val hasRouter: Boolean get() = profiles.isNotEmpty()
    fun savedPassword(profileId: String): String = loadPassword(profileId)

    fun saveRouter(profile: RouterProfile, newPassword: String) {
        profiles = (profiles.filterNot { it.id == profile.id } + profile)
        activeProfileId = profile.id
        password = newPassword
        saveProfiles()
        savePassword(profile.id, newPassword)
        client.updateCredentials(profile, newPassword)
        connectAndPoll()
    }

    fun switchRouter(profile: RouterProfile) {
        stopPolling()
        activeProfileId = profile.id
        password = loadPassword(profile.id)
        saveProfiles()
        previousBytes.clear()
        previousStationBytes.clear()
        snapshot = RouterSnapshot()
        client.updateCredentials(profile, password)
        connectAndPoll()
    }

    fun deleteRouter(profile: RouterProfile) {
        profiles = profiles.filterNot { it.id == profile.id }
        preferences.edit().remove("password_${profile.id}").apply()
        try {
            KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry("wrtpulse.router.${profile.id}")
        } catch (_: Exception) {
            snapshot = snapshot.copy(error = "Could not remove the saved router encryption key.")
        }
        if (activeProfileId == profile.id) {
            activeProfileId = profiles.firstOrNull()?.id
            if (profiles.isNotEmpty()) switchRouter(profiles.first())
            else {
                stopPolling()
                snapshot = RouterSnapshot()
            }
        }
        saveProfiles()
    }

    fun updateProfile(profile: RouterProfile) {
        profiles = profiles.map { if (it.id == profile.id) profile else it }
        saveProfiles()
        if (profile.id == activeProfileId) {
            if (profile.autoRefresh) startPolling() else stopPolling()
        }
    }

    fun connectAndPoll() {
        viewModelScope.launch {
            busy = true
            try {
                val route = client.connect()
                snapshot = snapshot.copy(route = route, error = null)
                loadBoardInfo()
                loadStaticInfo()
                refresh()
                if (activeProfile.autoRefresh) startPolling()
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                snapshot = snapshot.copy(route = "Offline", error = e.localizedMessage ?: "Unable to connect.")
            } finally {
                busy = false
            }
        }
    }

    fun startPolling() {
        polling?.cancel()
        polling = viewModelScope.launch {
            while (isActive) {
                delay(activeProfile.refreshSeconds.coerceIn(2, 10) * 1000L)
                if (activeProfile.autoRefresh) refresh()
            }
        }
    }

    fun stopPolling() {
        polling?.cancel()
        polling = null
    }

    fun refresh() {
        viewModelScope.launch {
            if (isPolling) return@launch
            isPolling = true
            try {
                val sys = client.call("system", "info")
                val mounts = safeCall("luci", "getMountPoints")
                val network = safeCall("network.interface", "dump")
                val devices = safeCall("luci-rpc", "getNetworkDevices")
                val leases = safeCall("luci-rpc", "getDHCPLeases", JSONObject().put("family", 4))
                val wireless = safeCall("luci-rpc", "getWirelessDevices")
                val connections = safeCall("luci", "getConntrackList")
                val interval = activeProfile.refreshSeconds.coerceAtLeast(2).toDouble()

                val loads = sys.optJSONArray("load")
                val memory = sys.optJSONObject("memory")
                val ifaceDump = network?.optJSONArray("interface")
                var wan = ""
                var lan = ""
                var dns = emptyList<String>()
                if (ifaceDump != null) {
                    for (i in 0 until ifaceDump.length()) {
                        val iface = ifaceDump.optJSONObject(i) ?: continue
                        val name = iface.optString("interface")
                        val address = iface.optJSONArray("ipv4-address")?.optJSONObject(0)?.optString("address").orEmpty()
                        if (name == "wan") {
                            wan = address
                            dns = iface.optJSONArray("dns-server").asStrings()
                        } else if (name == "lan") lan = address
                    }
                }
                val pingMs = dns.firstOrNull()?.let { target ->
                    try {
                        Regex("time=([0-9.]+)")
                            .find(client.exec("/bin/ping", listOf("-c", "1", "-W", "1", target)))
                            ?.groupValues?.get(1)?.toDoubleOrNull() ?: 0.0
                    } catch (_: Exception) {
                        0.0
                    }
                } ?: 0.0
                val tracked = listOf("ifb4wan", "wan", "br-lan", "eth0")
                val interfaces = tracked.mapNotNull { name ->
                    val dev = devices?.optJSONObject(name) ?: return@mapNotNull null
                    val stats = dev.optJSONObject("stats") ?: return@mapNotNull null
                    val rx = stats.optLong("rx_bytes")
                    val tx = stats.optLong("tx_bytes")
                    val old = previousBytes[name]
                    val down = if (old != null && rx >= old.first) (rx - old.first) * 8.0 / interval / 1_000_000 else 0.0
                    val up = if (old != null && tx >= old.second) (tx - old.second) * 8.0 / interval / 1_000_000 else 0.0
                    previousBytes[name] = rx to tx
                    InterfaceTraffic(name, dev.optBoolean("up", true), rx, tx, down, up)
                }
                val connArray = connections?.optJSONArray("result")
                var tcp = 0
                var udp = 0
                var other = 0
                val ipCounts = mutableMapOf<String, Int>()
                val flows = mutableListOf<ActiveFlow>()
                if (connArray != null) for (i in 0 until connArray.length()) {
                    val conn = connArray.optJSONObject(i) ?: continue
                    val protocol = conn.optString("layer4", "other").uppercase()
                    when (protocol) {
                        "TCP" -> tcp++
                        "UDP" -> udp++
                        else -> other++
                    }
                    val source = conn.optString("src")
                    val destination = conn.optString("dst")
                    val byteCount = conn.optLong("bytes")
                    if (byteCount > 0) {
                        flows += ActiveFlow(
                            protocol,
                            "$source:${conn.optString("sport")}",
                            "$destination:${conn.optString("dport")}",
                            byteCount
                        )
                    }
                    if (source.startsWith("192.168.")) ipCounts[source] = (ipCounts[source] ?: 0) + 1
                }
                val cpuCores = 4
                val route = client.activeRoute
                val history = (snapshot.history + TrafficSample(
                    interfaces.firstOrNull { it.name == selectedTrafficInterface }?.downloadMbps ?: 0.0,
                    interfaces.firstOrNull { it.name == selectedTrafficInterface }?.uploadMbps ?: 0.0,
                    pingMs,
                    ((loads?.optLong(0) ?: 0L) / 65536.0 / cpuCores * 100).coerceIn(0.0, 100.0),
                    memory?.let {
                        val total = it.optLong("total")
                        if (total > 0) (total - it.optLong("available")) * 100.0 / total else 0.0
                    } ?: 0.0,
                    tcp, udp, other
                )).takeLast(60)

                val deviceRows = readDevices(leases, wireless, ipCounts, interval)
                snapshot = snapshot.copy(
                    uptime = sys.optLong("uptime", snapshot.uptime),
                    load1 = loads?.optLong(0)?.div(65536.0) ?: snapshot.load1,
                    load5 = loads?.optLong(1)?.div(65536.0) ?: snapshot.load5,
                    load15 = loads?.optLong(2)?.div(65536.0) ?: snapshot.load15,
                    cpuCores = cpuCores,
                    memoryTotal = memory?.optLong("total") ?: snapshot.memoryTotal,
                    memoryAvailable = memory?.optLong("available") ?: snapshot.memoryAvailable,
                    overlayTotal = mountSize(mounts, "/overlay", "size"),
                    overlayAvailable = mountSize(mounts, "/overlay", "avail"),
                    wanIp = wan,
                    lanIp = lan,
                    dnsServers = dns,
                    dnsLatencyMs = pingMs,
                    connectionCount = connArray?.length() ?: 0,
                    interfaces = interfaces,
                    devices = deviceRows,
                    topFlows = flows.sortedByDescending { it.bytes }.take(10),
                    history = history,
                    route = route,
                    error = null
                )
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                snapshot = snapshot.copy(error = e.localizedMessage ?: "Router request failed.")
            } finally {
                isPolling = false
            }
        }
    }

    suspend fun call(objectName: String, method: String, params: JSONObject = JSONObject()): JSONObject =
        client.call(objectName, method, params)

    suspend fun exec(command: String, params: List<String> = emptyList()): String = client.exec(command, params)
    suspend fun getConfig(config: String): JSONObject = client.uciGet(config)
    suspend fun setConfig(config: String, section: String, values: JSONObject) = client.uciSet(config, section, values)
    suspend fun addConfig(config: String, type: String, values: JSONObject): String = client.uciAdd(config, type, values)
    suspend fun deleteConfig(config: String, section: String) = client.uciDelete(config, section)
    suspend fun commitConfig(config: String) = client.uciCommit(config)
    suspend fun applyConfig() = client.uciApply()

    fun runAction(block: suspend () -> Unit) {
        viewModelScope.launch {
            try {
                block()
                snapshot = snapshot.copy(error = null)
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                snapshot = snapshot.copy(error = e.localizedMessage ?: "The router rejected the request.")
            }
        }
    }

    fun showBanner(message: String) {
        snapshot = snapshot.copy(banner = message)
        viewModelScope.launch {
            delay(2800)
            if (snapshot.banner == message) snapshot = snapshot.copy(banner = null)
        }
    }

    fun loadConfig(config: String) {
        runAction { uciSections = getConfig(config) }
    }

    fun loadServices() {
        runAction { serviceStatus = call("rc", "list") }
    }

    fun loadStaticLeases() {
        runAction { staticLeases = getConfig("dhcp") }
    }

    fun loadPortForwards() {
        runAction { portForwards = getConfig("firewall") }
    }

    fun loadPackages() {
        runAction { packageList = call("rpc-sys", "packagelist", JSONObject().put("all", true)) }
    }

    fun loadProcesses() {
        runAction { processList = call("luci", "getProcessList") }
    }

    fun loadLeds() {
        runAction { ledList = call("luci", "getLEDs") }
    }

    fun loadSqm() {
        runAction { sqmConfig = getConfig("sqm") }
    }

    fun loadWifi() {
        runAction { wifiConfig = getConfig("wireless") }
    }

    fun loadDnsConfig() {
        runAction {
            val ab = getConfig("adblock-fast")
            val doh = getConfig("https-dns-proxy")
            dnsConfig = JSONObject().put("adblock-fast", ab).put("https-dns-proxy", doh)
        }
    }

    fun runDiagnostic(kind: String, host: String) {
        runAction {
            diagnosticsRunning = true
            try {
                diagnosticsOutput = when (kind) {
                    "Ping" -> exec("/bin/ping", listOf("-c", "4", host))
                    "NSLookup" -> exec("/usr/bin/nslookup", listOf(host))
                    else -> exec("/bin/traceroute", listOf("-m", "15", host))
                }
            } finally {
                diagnosticsRunning = false
            }
        }
    }

    fun refreshLogs() {
        runAction { kernelLogs = exec("/bin/dmesg", listOf("-r")).lines().takeLast(120).joinToString("\n") }
    }

    fun refreshStaticStatus() {
        viewModelScope.launch { loadStaticInfo() }
    }

    private suspend fun loadBoardInfo() {
        val board = client.call("system", "board")
        val system = board.optString("system")
        snapshot = snapshot.copy(
            hostName = board.optString("hostname"),
            model = board.optString("model"),
            processor = system,
            kernel = board.optString("kernel"),
            firmware = board.optJSONObject("release")?.optString("version").orEmpty()
        )
    }

    private suspend fun loadStaticInfo() {
        sqmConfig = try { getConfig("sqm") } catch (_: Exception) { JSONObject() }
        val sqm = sqmConfig.optJSONObject("eth1") ?: sqmConfig.optJSONObject(sqmConfig.keys().asSequence().firstOrNull())
        val sqmState = safeCall("rc", "list")?.optJSONObject("sqm")
        val adblock = safeCall(
            "luci.adblock-fast",
            "getInitStatus",
            JSONObject().put("name", "adblock-fast")
        )?.optJSONObject("adblock-fast")
        val doh = safeCall(
            "luci.https-dns-proxy",
            "getInitStatus",
            JSONObject().put("name", "https-dns-proxy")
        )?.optJSONObject("https-dns-proxy")
        val wireless = try { getConfig("wireless") } catch (_: Exception) { JSONObject() }
        val wifiIfaces = wireless.keys().asSequence().mapNotNull(wireless::optJSONObject)
            .filter { it.optString(".type") == "wifi-iface" }.toList()
        val wmmEnabled = wifiIfaces.any() && wifiIfaces.all { it.optString("wmm", "1") != "0" }
        snapshot = snapshot.copy(
            sqmEnabled = sqm?.optString("enabled") == "1",
            sqmRunning = sqmState?.optBoolean("running") == true,
            wifiWmmEnabled = wmmEnabled,
            adblockInstalled = adblock != null,
            adblockRunning = adblock?.optBoolean("running") == true,
            blockedDomainCount = adblock?.optInt("entries") ?: 0,
            dohInstalled = doh != null,
            dohRunning = doh?.optBoolean("running") == true
        )
    }

    private suspend fun safeCall(objectName: String, method: String, params: JSONObject = JSONObject()): JSONObject? =
        try { client.call(objectName, method, params) } catch (_: Exception) { null }

    private suspend fun readDevices(
        leasesResult: JSONObject?,
        wireless: JSONObject?,
        ipCounts: Map<String, Int>,
        interval: Double
    ): List<RouterDevice> {
        val leases = mutableMapOf<String, Pair<String, String>>()
        val leaseArray = leasesResult?.optJSONArray("dhcp_leases")
        if (leaseArray != null) for (i in 0 until leaseArray.length()) {
            val item = leaseArray.optJSONObject(i) ?: continue
            val mac = item.optString("macaddr").lowercase()
            if (mac.isNotBlank()) {
                val ip = item.optString("ipaddr")
                val host = item.optString("hostname").takeIf { it.isNotBlank() && it != "*" } ?: ip
                leases[mac] = host to ip
            }
        }
        val staticMacs = mutableSetOf<String>()
        val blockedMacs = mutableSetOf<String>()
        try {
            val dhcp = getConfig("dhcp")
            for (key in dhcp.keys()) {
                val row = dhcp.optJSONObject(key) ?: continue
                if (row.optString(".type") == "host") staticMacs += row.optString("mac").lowercase()
            }
            val firewall = getConfig("firewall")
            for (key in firewall.keys()) {
                val row = firewall.optJSONObject(key) ?: continue
                if (row.optString(".type") == "rule" && row.optString("name").startsWith("WrtPulseBlock_")) {
                    blockedMacs += row.optString("src_mac").lowercase()
                }
            }
        } catch (_: Exception) {
            // Keep the live lease list available if optional UCI permissions are missing.
        }
        val wirelessStations = mutableMapOf<String, StationInfo>()
        if (wireless != null) for (radioName in wireless.keys()) {
            val radio = wireless.optJSONObject(radioName) ?: continue
            val config = radio.optJSONObject("config")
            val band = if (config?.optString("band") == "5g") "5 GHz" else "2.4 GHz"
            val interfaces = radio.optJSONArray("interfaces") ?: continue
            for (i in 0 until interfaces.length()) {
                val iface = interfaces.optJSONObject(i) ?: continue
                val ifname = iface.optString("ifname")
                if (ifname.isBlank()) continue
                val ssid = iface.optJSONObject("config")?.optString("ssid") ?: band
                val assoc = safeCall("iwinfo", "assoclist", JSONObject().put("device", ifname))
                    ?.optJSONArray("results") ?: continue
                for (j in 0 until assoc.length()) {
                    val station = assoc.optJSONObject(j) ?: continue
                    val mac = station.optString("mac").lowercase()
                    if (mac.isNotBlank()) {
                        val rxBytes = station.optJSONObject("rx")?.optLong("bytes") ?: 0L
                        val txBytes = station.optJSONObject("tx")?.optLong("bytes") ?: 0L
                        val previous = previousStationBytes[mac]
                        val down = if (previous != null && txBytes >= previous.second) {
                            (txBytes - previous.second) * 8.0 / interval / 1000
                        } else 0.0
                        val up = if (previous != null && rxBytes >= previous.first) {
                            (rxBytes - previous.first) * 8.0 / interval / 1000
                        } else 0.0
                        previousStationBytes[mac] = rxBytes to txBytes
                        wirelessStations[mac] = StationInfo(band, ssid, ifname, station.optInt("signal", -99), down, up)
                    }
                }
            }
        }
        return (leases.keys + wirelessStations.keys).distinct().map { mac ->
            val lease = leases[mac]
            val station = wirelessStations[mac]
            val ip = lease?.second ?: "—"
            val count = ipCounts[ip] ?: 0
            val name = lease?.first ?: mac.uppercase()
            RouterDevice(
                name = name,
                ip = ip,
                mac = mac.uppercase(),
                vendor = macVendor(mac),
                band = station?.band ?: if (count > 0) "Wired" else "Offline",
                ssid = station?.ssid ?: if (count > 0) "Ethernet" else "—",
                interfaceName = station?.interfaceName.orEmpty(),
                online = station != null || count > 0,
                signalDbm = station?.signal,
                downloadKbps = station?.downloadKbps ?: 0.0,
                uploadKbps = station?.uploadKbps ?: 0.0,
                connections = count,
                blocked = mac in blockedMacs,
                staticIp = mac in staticMacs
            )
        }.sortedWith(compareByDescending<RouterDevice> { it.online }.thenBy { it.name })
    }

    private data class StationInfo(
        val band: String,
        val ssid: String,
        val interfaceName: String,
        val signal: Int,
        val downloadKbps: Double,
        val uploadKbps: Double
    )

    private fun mountSize(mounts: JSONObject?, mountName: String, field: String): Long {
        val rows = mounts?.optJSONArray("result") ?: return 0
        for (i in 0 until rows.length()) {
            val row = rows.optJSONObject(i) ?: continue
            if (row.optString("mount") == mountName) return row.optLong(field)
        }
        return 0
    }

    private fun loadProfiles(): List<RouterProfile> {
        val rows = try { JSONArray(preferences.getString("profiles", "[]")) } catch (_: Exception) { JSONArray() }
        return (0 until rows.length()).mapNotNull { i ->
            val row = rows.optJSONObject(i) ?: return@mapNotNull null
            RouterProfile(
                id = row.optString("id").ifBlank { java.util.UUID.randomUUID().toString() },
                name = row.optString("name"),
                lanHost = row.optString("lanHost"),
                tailscaleHost = row.optString("tailscaleHost"),
                useHttps = row.optBoolean("useHttps"),
                username = row.optString("username", "root"),
                refreshSeconds = row.optInt("refreshSeconds", 3),
                autoRefresh = row.optBoolean("autoRefresh", true),
                requireBiometric = row.optBoolean("requireBiometric"),
                appearance = row.optString("appearance", "dark")
            )
        }
    }

    private fun saveProfiles() {
        val rows = JSONArray()
        profiles.forEach { profile ->
            rows.put(JSONObject()
                .put("id", profile.id).put("name", profile.name)
                .put("lanHost", profile.lanHost).put("tailscaleHost", profile.tailscaleHost)
                .put("useHttps", profile.useHttps).put("username", profile.username)
                .put("refreshSeconds", profile.refreshSeconds).put("autoRefresh", profile.autoRefresh)
                .put("requireBiometric", profile.requireBiometric).put("appearance", profile.appearance))
        }
        preferences.edit().putString("profiles", rows.toString()).putString("active_profile", activeProfileId).apply()
    }

    private fun loadPassword(id: String): String {
        val encoded = preferences.getString("password_$id", null) ?: return ""
        return try {
            val packed = Base64.decode(encoded, Base64.NO_WRAP)
            val iv = packed.copyOfRange(0, 12)
            val encrypted = packed.copyOfRange(12, packed.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, secretKey(id), GCMParameterSpec(128, iv))
            String(cipher.doFinal(encrypted), Charsets.UTF_8)
        } catch (_: Exception) { "" }
    }

    private fun savePassword(id: String, value: String) {
        try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, secretKey(id))
            val packed = cipher.iv + cipher.doFinal(value.toByteArray(Charsets.UTF_8))
            preferences.edit().putString("password_$id", Base64.encodeToString(packed, Base64.NO_WRAP)).apply()
        } catch (e: Exception) {
            snapshot = snapshot.copy(error = "Could not securely save the router password: ${e.localizedMessage}")
        }
    }

    private fun secretKey(id: String): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val alias = "wrtpulse.router.$id"
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build())
        return generator.generateKey()
    }

    override fun onCleared() {
        stopPolling()
        super.onCleared()
    }
}

private fun JSONArray?.asStrings(): List<String> {
    if (this == null) return emptyList()
    return (0 until length()).mapNotNull { optString(it).takeIf(String::isNotBlank) }
}
