package com.local.wrtpulse

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale

@Composable
fun RouterEditorDialog(
    store: RouterStore,
    existing: RouterProfile?,
    onDismiss: () -> Unit,
    forceVisible: Boolean = false
) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var lan by remember { mutableStateOf(existing?.lanHost ?: "192.168.1.1") }
    var tailscale by remember { mutableStateOf(existing?.tailscaleHost.orEmpty()) }
    var username by remember { mutableStateOf(existing?.username ?: "root") }
    var password by remember { mutableStateOf("") }
    var https by remember { mutableStateOf(existing?.useHttps ?: false) }
    val form: @Composable ColumnScope.() -> Unit = {
        Text("Enter your OpenWrt router address and rpcd login. WrtPulse connects directly to the built-in /ubus API.")
        OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("Nickname") }, singleLine = true)
        OutlinedTextField(lan, { lan = it }, Modifier.fillMaxWidth(), label = { Text("LAN host") }, singleLine = true)
        OutlinedTextField(tailscale, { tailscale = it }, Modifier.fillMaxWidth(), label = { Text("Tailscale host (optional)") }, singleLine = true)
        OutlinedTextField(username, { username = it }, Modifier.fillMaxWidth(), label = { Text("Username") }, singleLine = true)
        OutlinedTextField(
            password,
            { password = it },
            Modifier.fillMaxWidth(),
            label = { Text(if (existing == null) "Root password" else "New password (leave blank to keep saved)") },
            visualTransformation = PasswordVisualTransformation(),
            singleLine = true
        )
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Use HTTPS", Modifier.weight(1f))
            Switch(https, { https = it })
        }
    }
    val buttons: @Composable RowScope.() -> Unit = {
        if (!forceVisible) TextButton(onClick = onDismiss) { Text("Cancel") }
        Button(onClick = {
            val saved = existing?.let { current -> store.profiles.firstOrNull { it.id == current.id } }
            val profile = RouterProfile(
                id = existing?.id ?: java.util.UUID.randomUUID().toString(),
                name = name.trim(),
                lanHost = lan.trim(),
                tailscaleHost = tailscale.trim(),
                useHttps = https,
                username = username.trim().ifBlank { "root" },
                refreshSeconds = existing?.refreshSeconds ?: 3,
                autoRefresh = existing?.autoRefresh ?: true,
                requireBiometric = existing?.requireBiometric ?: false,
                appearance = existing?.appearance ?: "dark"
            )
            val secret = password.ifBlank { if (saved != null) store.savedPassword(profile.id) else "" }
            store.saveRouter(profile, secret)
            onDismiss()
        }, enabled = lan.isNotBlank() || tailscale.isNotBlank()) { Text("Connect & Save") }
    }
    AlertDialog(
        onDismissRequest = { if (!forceVisible) onDismiss() },
        title = { Text(if (existing == null) "Add OpenWrt Router" else "Edit Router") },
        text = {
            Column(
                Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(9.dp),
                content = form
            )
        },
        confirmButton = { Row(horizontalArrangement = Arrangement.spacedBy(6.dp), content = buttons) }
    )
}

@Composable
fun RouterListDialog(store: RouterStore, onDismiss: () -> Unit, onAdd: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Saved Routers") },
        text = {
            Column(Modifier.heightIn(max = 430.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                store.profiles.forEach { profile ->
                    Surface(
                        onClick = { store.switchRouter(profile); onDismiss() },
                        shape = MaterialTheme.shapes.medium,
                        color = MaterialTheme.colorScheme.surfaceVariant
                    ) {
                        Row(Modifier.fillMaxWidth().padding(11.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(profile.displayName, fontWeight = FontWeight.Bold)
                                Text("${profile.lanHost} ${profile.tailscaleHost}", style = MaterialTheme.typography.bodySmall)
                            }
                            if (profile.id == store.activeProfileId) Text("✓", color = MaterialTheme.colorScheme.primary)
                            TextButton(onClick = { store.deleteRouter(profile) }) { Text("Delete") }
                        }
                    }
                }
                TextButton(onClick = onAdd) { Text("+ Add Another Router") }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Done") } }
    )
}

@Composable
fun ToolPage(store: RouterStore, page: String, onOpen: (String) -> Unit) {
    LaunchedEffect(page) {
        when (page) {
            "SQM CAKE QoS" -> store.loadSqm()
            "Wi-Fi Settings" -> store.loadWifi()
            "AdBlock-Fast & DoH" -> store.loadDnsConfig()
            "DHCP & Static Leases" -> store.loadStaticLeases()
            "Firewall & Port Forwarding" -> store.loadPortForwards()
            "Startup Services" -> store.loadServices()
            "Running Processes" -> store.loadProcesses()
            "LED Status" -> store.loadLeds()
            "Universal UCI Editor" -> store.loadConfig("network")
        }
    }
    when (page) {
        "SQM CAKE QoS" -> SqmScreen(store)
        "Wi-Fi Settings" -> WifiSettingsScreen(store)
        "Wi-Fi Channel Analyzer" -> WifiScannerScreen(store)
        "Guest Wi-Fi & QR Poster" -> GuestWifiScreen(store)
        "AdBlock-Fast & DoH" -> DnsScreen(store)
        "Firewall & Port Forwarding" -> PortForwardScreen(store)
        "DHCP & Static Leases" -> StaticLeaseScreen(store)
        "WAN DNS Settings" -> WanDnsScreen(store)
        "Network Diagnostics" -> DiagnosticsScreen(store)
        "Broadband Speed Test" -> SpeedTestScreen()
        "Network Health Check" -> HealthScreen(store)
        "Package Manager (apk)" -> PackageScreen(store)
        "Startup Services" -> ServicesToolScreen(store)
        "Running Processes" -> ProcessScreen(store)
        "LED Status" -> LedScreen(store)
        "Universal UCI Editor" -> UciEditorScreen(store)
        "System / Kernel Logs" -> LogsScreen(store)
        "Reboot Router" -> RebootScreen(store)
        else -> Text("Select a router service.", Modifier.padding(18.dp))
    }
}

@Composable
private fun SqmScreen(store: RouterStore) {
    val config = store.sqmConfig
    val section = remember(config) { config.optJSONObject("eth1") ?: config.optJSONObject(config.keys().asSequence().firstOrNull()) ?: JSONObject() }
    val sectionName = remember(config) { config.keys().asSequence().firstOrNull { config.optJSONObject(it) != null } ?: "eth1" }
    var enabled by remember(section) { mutableStateOf(section.optString("enabled", "0") == "1") }
    val download = remember(section) { mutableStateOf(section.optString("download", "0")) }
    val upload = remember(section) { mutableStateOf(section.optString("upload", "0")) }
    val iface = remember(section) { mutableStateOf(section.optString("interface", "wan")) }
    val qdisc = remember(section) { mutableStateOf(section.optString("qdisc", "cake")) }
    val script = remember(section) { mutableStateOf(section.optString("script", "piece_of_cake.qos")) }
    val iopts = remember(section) { mutableStateOf(section.optString("iqdisc_opts")) }
    val eopts = remember(section) { mutableStateOf(section.optString("eqdisc_opts")) }
    val link = remember(section) { mutableStateOf(section.optString("linklayer", "ethernet")) }
    val overhead = remember(section) { mutableStateOf(section.optString("overhead", "44")) }
    var result by remember { mutableStateOf("") }
    var testing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item {
            PulseCard("Status") {
                InfoLine("SQM", if (store.snapshot.sqmRunning) "Active" else "Disabled")
                SwitchRow("Enable SQM", enabled) { value ->
                    enabled = value
                    store.runAction {
                        store.setConfig("sqm", sectionName, JSONObject().put("enabled", if (value) "1" else "0"))
                        store.commitConfig("sqm")
                        store.call("rc", "init", JSONObject().put("name", "sqm").put("action", "restart"))
                    }
                }
            }
        }
        item {
            PulseCard("Basic Settings") {
                TextFieldValue("Interface", iface.value) { iface.value = it }
                TextFieldValue("Download (kbit/s)", download.value, true) { download.value = it }
                TextFieldValue("Upload (kbit/s)", upload.value, true) { upload.value = it }
                DropField("Queue discipline", qdisc.value, listOf("cake", "fq_codel", "codel", "pie")) { qdisc.value = it }
                DropField("Queue script", script.value, listOf("piece_of_cake.qos", "layer_cake.qos", "simple.qos", "simplest.qos")) { script.value = it }
                TextFieldValue("Ingress qdisc options", iopts.value) { iopts.value = it }
                TextFieldValue("Egress qdisc options", eopts.value) { eopts.value = it }
                DropField("Link layer", link.value, listOf("ethernet", "atm", "none")) { link.value = it }
                TextFieldValue("Per-packet overhead", overhead.value, true) { overhead.value = it }
                var ingressEcn by remember(section) { mutableStateOf(section.optString("ingress_ecn", "ECN")) }
                var egressEcn by remember(section) { mutableStateOf(section.optString("egress_ecn", "NOECN")) }
                DropField("Ingress ECN", ingressEcn, listOf("ECN", "NOECN")) { ingressEcn = it }
                DropField("Egress ECN", egressEcn, listOf("NOECN", "ECN")) { egressEcn = it }
                OutlinedButton(onClick = { iopts.value = "nat dual-dsthost"; eopts.value = "nat dual-srchost"; qdisc.value = "cake"; script.value = "piece_of_cake.qos" }) {
                    Text("Apply Recommended Per-Host Fairness")
                }
                Button(onClick = { store.runAction {
                    store.setConfig("sqm", sectionName, JSONObject()
                        .put("enabled", if (enabled) "1" else "0")
                        .put("interface", iface.value).put("download", download.value).put("upload", upload.value)
                        .put("qdisc", qdisc.value).put("script", script.value).put("iqdisc_opts", iopts.value)
                        .put("eqdisc_opts", eopts.value).put("linklayer", link.value).put("overhead", overhead.value)
                        .put("ingress_ecn", ingressEcn)
                        .put("egress_ecn", egressEcn))
                    store.commitConfig("sqm")
                    store.call("rc", "init", JSONObject().put("name", "sqm").put("action", "restart"))
                    store.showBanner("SQM saved and restarted")
                } }) { Text("Save & Restart SQM") }
            }
        }
        item {
            PulseCard("Broadband Speed Test") {
                if (result.isNotBlank()) Text(result)
                Button(enabled = !testing, onClick = {
                    scope.launch {
                        testing = true
                        result = "Testing download…"
                        try {
                            val (down, up) = measureSpeed()
                            result = "Down: ${down.fmt(1)} Mbps · Up: ${up.fmt(1)} Mbps"
                        } catch (e: Exception) { result = "Speed test failed: ${e.localizedMessage}" }
                        testing = false
                    }
                }) { Text(if (testing) "Testing…" else "Run Speed Test") }
            }
        }
    }
}

@Composable
private fun WifiSettingsScreen(store: RouterStore) {
    val config = store.wifiConfig
    val sections = remember(config) { config.jsonObjectEntries().filter { it.value.optString(".type") == "wifi-iface" }.map { it.key to it.value } }
    val radios = remember(config) { config.jsonObjectEntries().filter { it.value.optString(".type") == "wifi-device" }.associate { it.value.optString("name", it.key) to it.key } }
    var showQr by remember { mutableStateOf<Pair<String, String>?>(null) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items(sections.ifEmpty { listOf("default_radio0" to JSONObject()) }, key = { it.first }) { (sectionName, wifi) ->
            val ssid = remember(wifi) { mutableStateOf(wifi.optString("ssid")) }
            val key = remember(wifi) { mutableStateOf(wifi.optString("key")) }
            val encryption = remember(wifi) { mutableStateOf(wifi.optString("encryption", "psk2")) }
            val wmm = remember(wifi) { mutableStateOf(wifi.optString("wmm", "1") != "0") }
            val disabled = remember(wifi) { mutableStateOf(wifi.optString("disabled") == "1") }
            val radioName = wifi.optString("device", "radio0")
            val radioSection = radios[radioName] ?: radioName
            val radio = config.optJSONObject(radioSection) ?: JSONObject()
            val channel = remember(radio) { mutableStateOf(radio.optString("channel", "auto")) }
            val mode = remember(radio) { mutableStateOf(radio.optString("htmode", "HT20")) }
            val country = remember(radio) { mutableStateOf(radio.optString("country")) }
            val txpower = remember(radio) { mutableStateOf(radio.optString("txpower")) }
            PulseCard(if (radio.optString("band") == "5g") "5 GHz" else "2.4 GHz") {
                TextFieldValue("SSID", ssid.value) { ssid.value = it }
                TextFieldValue("Wi-Fi password", key.value, secret = true) { key.value = it }
                TextFieldValue("Channel", channel.value) { channel.value = it }
                TextFieldValue("HT mode", mode.value) { mode.value = it }
                TextFieldValue("Country code", country.value) { country.value = it }
                TextFieldValue("Transmit power", txpower.value, true) { txpower.value = it }
                DropField("Encryption", encryption.value, listOf("psk2", "sae", "psk2+ccmp", "none")) { selected ->
                    encryption.value = selected
                }
                SwitchRow("WMM (required for 802.11n/ac)", wmm.value) { checked ->
                    wmm.value = checked
                    store.runAction {
                        store.setConfig("wireless", sectionName, JSONObject().put("wmm", if (checked) "1" else "0"))
                        store.commitConfig("wireless")
                        store.exec("/sbin/wifi", listOf("reload"))
                    }
                }
                SwitchRow("Disable radio", disabled.value) { checked ->
                    disabled.value = checked
                    store.runAction {
                        store.setConfig("wireless", sectionName, JSONObject().put("disabled", if (checked) "1" else "0"))
                        store.commitConfig("wireless")
                        store.exec("/sbin/wifi", listOf("reload"))
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = { store.runAction {
                        store.setConfig("wireless", radioSection, JSONObject()
                            .put("channel", channel.value).put("htmode", mode.value)
                            .put("country", country.value).put("txpower", txpower.value))
                        store.setConfig("wireless", sectionName, JSONObject()
                            .put("ssid", ssid.value).put("key", key.value).put("encryption", encryption.value)
                            .put("wmm", if (wmm.value) "1" else "0").put("disabled", if (disabled.value) "1" else "0"))
                        store.commitConfig("wireless")
                        store.exec("/sbin/wifi", listOf("reload"))
                        store.showBanner("Wi-Fi saved and reloading")
                    } }) { Text("Save & Reload") }
                    OutlinedButton(onClick = { showQr = ssid.value to key.value }) { Text("Show QR") }
                }
            }
        }
    }
    showQr?.let { (ssid, password) ->
        AlertDialog(
            onDismissRequest = { showQr = null },
            title = { Text("Wi-Fi QR Code") },
            text = {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(ssid, fontWeight = FontWeight.Bold)
                    val bitmap = remember(ssid, password) { wifiQr(ssid, password) }
                    if (bitmap != null) Image(bitmap.asImageBitmap(), null, Modifier.size(230.dp))
                    Text("Scan with a camera to join this network.", style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = { TextButton(onClick = { showQr = null }) { Text("Done") } }
        )
    }
}

@Composable
private fun WifiScannerScreen(store: RouterStore) {
    var scanning by remember { mutableStateOf(false) }
    var rows by remember { mutableStateOf(listOf<String>()) }
    Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Button(enabled = !scanning, onClick = {
            store.runAction {
                scanning = true
                val found = mutableListOf<Pair<Int, String>>()
                val wireless = store.call("luci-rpc", "getWirelessDevices")
                wireless.keys().forEach { radioKey ->
                    val radio = wireless.optJSONObject(radioKey) ?: return@forEach
                    val band = if (radio.optJSONObject("config")?.optString("band") == "5g") "5 GHz" else "2.4 GHz"
                    val interfaces = radio.optJSONArray("interfaces") ?: return@forEach
                    for (i in 0 until interfaces.length()) {
                        val dev = interfaces.optJSONObject(i)?.optString("ifname").orEmpty()
                        if (dev.isBlank()) continue
                        val scan = store.call("iwinfo", "scan", JSONObject().put("device", dev)).optJSONArray("results") ?: continue
                        for (j in 0 until scan.length()) {
                            val item = scan.optJSONObject(j) ?: continue
                            found += item.optInt("signal", -99) to "${item.optString("ssid").ifBlank { "Hidden Network" }} · $band · channel ${item.optInt("channel")} · ${item.optInt("signal")} dBm"
                        }
                    }
                }
                rows = found.sortedByDescending { it.first }.map { it.second }
                scanning = false
            }
        }) { Text(if (scanning) "Scanning…" else "Rescan Nearby Channels") }
        if (rows.isEmpty()) Text("Run a scan to analyze nearby 2.4 GHz and 5 GHz interference.", color = MaterialTheme.colorScheme.onSurfaceVariant)
        rows.forEach { Text(it, Modifier.fillMaxWidth().padding(8.dp)) }
    }
}

@Composable
private fun GuestWifiScreen(store: RouterStore) {
    var ssid by remember { mutableStateOf("Guest-WiFi") }
    var password by remember { mutableStateOf("") }
    Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        PulseCard("Create Isolated Guest Wi-Fi") {
            TextFieldValue("Guest SSID", ssid) { ssid = it }
            TextFieldValue("Guest password (8+ characters)", password, secret = true) { password = it }
            Button(enabled = ssid.isNotBlank() && password.length >= 8, onClick = { store.runAction {
                store.addConfig("wireless", "wifi-iface", JSONObject()
                    .put("device", "radio0").put("mode", "ap").put("network", "lan")
                    .put("ssid", ssid).put("encryption", "psk2").put("key", password)
                    .put("isolate", "1").put("wmm", "1"))
                store.commitConfig("wireless")
                store.exec("/sbin/wifi", listOf("reload"))
                store.showBanner("Isolated guest network created")
            } }) { Text("Create & Reload Wi-Fi") }
            Text("Client isolation is enabled for the guest SSID.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun DnsScreen(store: RouterStore) {
    val ab = store.dnsConfig.optJSONObject("adblock-fast") ?: JSONObject()
    val abConfig = ab.optJSONObject("config") ?: JSONObject()
    val doh = store.dnsConfig.optJSONObject("https-dns-proxy") ?: JSONObject()
    val dohConfig = doh.optJSONObject("config") ?: JSONObject()
    var forceAdblockDns by remember(abConfig) { mutableStateOf(abConfig.optString("force_dns") == "1") }
    var forceDohDns by remember(dohConfig) { mutableStateOf(dohConfig.optString("force_dns") == "1") }
    var dohIpv4Only by remember(dohConfig) { mutableStateOf(dohConfig.optString("force_ip_family", "4") == "4") }
    var domain by remember { mutableStateOf("") }
    var allowDomain by remember { mutableStateOf("") }
    var listName by remember { mutableStateOf("") }
    var listUrl by remember { mutableStateOf("") }
    var resolver by remember { mutableStateOf("") }
    var customResolver by remember { mutableStateOf("") }
    var customBootstrap by remember { mutableStateOf("") }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item {
            PulseCard("AdBlock-Fast") {
                val status = store.run { snapshot.adblockRunning }
                SwitchRow("Enable AdBlock-Fast", status) { enabled -> serviceAction(store, "adblock-fast", if (enabled) "start" else "stop") }
                SwitchRow("Force router DNS (53/853)", forceAdblockDns) { enabled ->
                    forceAdblockDns = enabled
                    store.runAction {
                        store.setConfig("adblock-fast", "config", JSONObject().put("force_dns", if (enabled) "1" else "0"))
                        store.commitConfig("adblock-fast")
                        store.call("luci.adblock-fast", "setInitAction", JSONObject().put("name", "adblock-fast").put("action", "restart"))
                    }
                }
                InfoLine("Blocked domains", if (store.snapshot.adblockInstalled) "${store.snapshot.blockedDomainCount}" else "Not installed")
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { serviceAction(store, "adblock-fast", "pause") }) { Text("Pause") }
                    OutlinedButton(onClick = { serviceAction(store, "adblock-fast", "reload") }) { Text("Reload Lists") }
                }
            }
        }
        item {
            PulseCard("Blocklists") {
                ab.jsonObjectEntries().filter { it.value.optString(".type") == "file_url" }.forEach { (section, row) ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(row.optString("name", section), fontWeight = FontWeight.SemiBold)
                            Text(row.optString("url"), style = MaterialTheme.typography.bodySmall)
                        }
                        TextButton(onClick = { store.runAction {
                            store.setConfig("adblock-fast", section, JSONObject().put("enabled", if (row.optString("enabled") == "0") "1" else "0"))
                            store.commitConfig("adblock-fast")
                            store.call("luci.adblock-fast", "setInitAction", JSONObject().put("name", "adblock-fast").put("action", "reload"))
                            store.loadDnsConfig()
                        } }) { Text(if (row.optString("enabled") == "0") "Enable" else "Disable") }
                        TextButton(onClick = { store.runAction {
                            store.deleteConfig("adblock-fast", section)
                            store.commitConfig("adblock-fast")
                            store.call("luci.adblock-fast", "setInitAction", JSONObject().put("name", "adblock-fast").put("action", "reload"))
                            store.loadDnsConfig()
                        } }) { Text("Delete") }
                    }
                }
                TextFieldValue("List name", listName) { listName = it }
                TextFieldValue("List URL", listUrl) { listUrl = it }
                Button(onClick = { store.runAction {
                    store.addConfig("adblock-fast", "file_url", JSONObject().put("name", listName).put("url", listUrl).put("action", "block").put("enabled", "1"))
                    store.commitConfig("adblock-fast")
                    store.call("luci.adblock-fast", "setInitAction", JSONObject().put("name", "adblock-fast").put("action", "reload"))
                    store.loadDnsConfig()
                } }, enabled = listName.isNotBlank() && listUrl.startsWith("https://")) { Text("Add Blocklist") }
            }
        }
        item {
            PulseCard("Allowed and Blocked Domains") {
                TextFieldValue("Domain to allow", allowDomain) { allowDomain = it }
                Button(onClick = { mutateDomainList(store, "allowed_domain", allowDomain); allowDomain = "" }, enabled = allowDomain.isNotBlank()) { Text("Whitelist Domain") }
                TextFieldValue("Domain to block", domain) { domain = it }
                Button(onClick = { mutateDomainList(store, "blocked_domain", domain); domain = "" }, enabled = domain.isNotBlank()) { Text("Block Domain") }
                DomainList(store, "allowed_domain", stringList(abConfig.opt("allowed_domain")))
                DomainList(store, "blocked_domain", stringList(abConfig.opt("blocked_domain")))
            }
        }
        item {
            PulseCard("DNS-over-HTTPS") {
                SwitchRow("https-dns-proxy running", store.snapshot.dohRunning) { serviceAction(store, "https-dns-proxy", if (it) "start" else "stop") }
                SwitchRow("Force router DNS", forceDohDns) { enabled ->
                    forceDohDns = enabled
                    store.runAction {
                        store.setConfig("https-dns-proxy", "config", JSONObject().put("force_dns", if (enabled) "1" else "0"))
                        store.commitConfig("https-dns-proxy")
                        store.call("luci.https-dns-proxy", "setInitAction", JSONObject().put("name", "https-dns-proxy").put("action", "restart"))
                    }
                }
                SwitchRow("IPv4 only", dohIpv4Only) { enabled ->
                    dohIpv4Only = enabled
                    store.runAction {
                        store.setConfig("https-dns-proxy", "config", JSONObject().put("force_ip_family", if (enabled) "4" else "auto"))
                        store.commitConfig("https-dns-proxy")
                        store.call("luci.https-dns-proxy", "setInitAction", JSONObject().put("name", "https-dns-proxy").put("action", "restart"))
                    }
                }
                doh.jsonObjectEntries().filter { it.value.optString(".type") == "https-dns-proxy" }.forEach { (section, row) ->
                    InfoLine(row.optString("resolver_url"), "Port ${row.optString("listen_port")}")
                    TextButton(onClick = { store.runAction {
                        store.deleteConfig("https-dns-proxy", section)
                        store.commitConfig("https-dns-proxy")
                        store.call("luci.https-dns-proxy", "setInitAction", JSONObject().put("name", "https-dns-proxy").put("action", "restart"))
                        store.loadDnsConfig()
                    } }) { Text("Remove resolver") }
                }
                DropField("Add resolver preset", resolver, listOf("Cloudflare", "Quad9", "AdGuard", "Google", "Custom")) { resolver = it }
                if (resolver == "Custom") {
                    TextFieldValue("Resolver URL", customResolver) { customResolver = it }
                    TextFieldValue("Bootstrap DNS", customBootstrap) { customBootstrap = it }
                }
                Button(onClick = {
                    val preset = when (resolver) {
                        "Cloudflare" -> "https://cloudflare-dns.com/dns-query" to "1.1.1.1,1.0.0.1"
                        "Quad9" -> "https://dns.quad9.net/dns-query" to "9.9.9.9,149.112.112.112"
                        "AdGuard" -> "https://dns.adguard-dns.com/dns-query" to "94.140.14.14,94.140.15.15"
                        "Google" -> "https://dns.google/dns-query" to "8.8.8.8,8.8.4.4"
                        else -> customResolver to customBootstrap
                    }
                    val nextPort = (5053 + doh.jsonObjectEntries().count { it.value.optString(".type") == "https-dns-proxy" }).toString()
                    store.runAction {
                        store.addConfig("https-dns-proxy", "https-dns-proxy", JSONObject().put("resolver_url", preset.first).put("bootstrap_dns", preset.second).put("listen_port", nextPort))
                        store.commitConfig("https-dns-proxy")
                        store.call("luci.https-dns-proxy", "setInitAction", JSONObject().put("name", "https-dns-proxy").put("action", "restart"))
                        store.loadDnsConfig()
                    }
                }, enabled = resolver.isNotBlank() && (resolver != "Custom" || (customResolver.startsWith("https://") && customBootstrap.isNotBlank()))) { Text("Add DoH Provider") }
            }
        }
    }
}

private fun serviceAction(store: RouterStore, service: String, action: String) {
    store.runAction {
        store.call("luci.$service", "setInitAction", JSONObject().put("name", service).put("action", action))
        store.refreshStaticStatus()
        store.showBanner("$service: $action")
    }
}

@Composable
private fun DomainList(store: RouterStore, option: String, domains: List<String>) {
    Text(if (option == "allowed_domain") "Allowed domains" else "Blocked domains", style = MaterialTheme.typography.labelLarge)
    if (domains.isEmpty()) Text("None", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    domains.forEach { domain ->
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(domain, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
            TextButton(onClick = { store.runAction {
                val config = store.getConfig("adblock-fast").optJSONObject("config") ?: JSONObject()
                val next = stringList(config.opt(option)).filterNot { it == domain }
                store.setConfig("adblock-fast", "config", JSONObject().put(option, JSONArray(next)))
                store.commitConfig("adblock-fast")
                store.call("luci.adblock-fast", "setInitAction", JSONObject().put("name", "adblock-fast").put("action", "reload"))
                store.loadDnsConfig()
            } }) { Text("Remove") }
        }
    }
}

private fun mutateDomainList(store: RouterStore, option: String, value: String) {
    store.runAction {
        val config = store.getConfig("adblock-fast").optJSONObject("config") ?: JSONObject()
        val list = stringList(config.opt(option)).toMutableList()
        val domain = value.trim().lowercase()
        if (domain.isNotBlank() && domain !in list) list += domain
        store.setConfig("adblock-fast", "config", JSONObject().put(option, JSONArray(list)))
        store.commitConfig("adblock-fast")
        store.call("luci.adblock-fast", "setInitAction", JSONObject().put("name", "adblock-fast").put("action", "reload"))
        store.loadDnsConfig()
    }
}

@Composable
private fun PortForwardScreen(store: RouterStore) {
    var name by remember { mutableStateOf("") }
    var port by remember { mutableStateOf("") }
    var ip by remember { mutableStateOf("192.168.1.") }
    var intPort by remember { mutableStateOf("") }
    var protocol by remember { mutableStateOf("tcp udp") }
    val rows = store.portForwards?.jsonObjectEntries()?.filter { it.value.optString(".type") == "redirect" }.orEmpty()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item {
            PulseCard("Add Port Forward") {
                TextFieldValue("Rule name", name) { name = it }
                TextFieldValue("External port", port, true) { port = it }
                TextFieldValue("Target LAN IP", ip) { ip = it }
                TextFieldValue("Internal port (optional)", intPort, true) { intPort = it }
                DropField("Protocol", protocol, listOf("tcp udp", "tcp", "udp")) { protocol = it }
                Button(enabled = port.isNotBlank() && ip.isNotBlank(), onClick = { store.runAction {
                    store.addConfig("firewall", "redirect", JSONObject()
                        .put("name", name.ifBlank { "Port $port" }).put("src", "wan").put("dest", "lan")
                        .put("proto", protocol).put("src_dport", port).put("dest_ip", ip)
                        .put("dest_port", intPort.ifBlank { port }).put("target", "DNAT"))
                    store.commitConfig("firewall")
                    store.call("rc", "init", JSONObject().put("name", "firewall").put("action", "restart"))
                    store.loadPortForwards()
                } }) { Text("Add Port Forward") }
            }
        }
        item { PulseCard("Active Port Forwards (${rows.size})") {
            rows.forEach { (section, row) ->
                InfoLine(row.optString("name", section), "${row.optString("proto")} :${row.optString("src_dport")} → ${row.optString("dest_ip")}:${row.optString("dest_port")}")
                TextButton(onClick = { store.runAction {
                    store.deleteConfig("firewall", section); store.commitConfig("firewall")
                    store.call("rc", "init", JSONObject().put("name", "firewall").put("action", "restart"))
                    store.loadPortForwards()
                } }) { Text("Delete rule") }
            }
        } }
    }
}

@Composable
private fun StaticLeaseScreen(store: RouterStore) {
    var name by remember { mutableStateOf("") }
    var mac by remember { mutableStateOf("") }
    var ip by remember { mutableStateOf("192.168.1.") }
    val rows = store.staticLeases?.jsonObjectEntries()?.filter { it.value.optString(".type") == "host" }.orEmpty()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item { PulseCard("Add Static DHCP Lease") {
            TextFieldValue("Device name", name) { name = it }
            TextFieldValue("MAC address", mac) { mac = it }
            TextFieldValue("Static IP", ip) { ip = it }
            Button(onClick = { store.runAction {
                store.addConfig("dhcp", "host", JSONObject().put("name", name).put("mac", mac).put("ip", ip))
                store.commitConfig("dhcp")
                store.call("rc", "init", JSONObject().put("name", "dnsmasq").put("action", "restart"))
                store.loadStaticLeases()
            } }, enabled = name.isNotBlank() && mac.isNotBlank() && ip.isNotBlank()) { Text("Save Static Lease") }
        } }
        item { PulseCard("Saved Static Leases (${rows.size})") {
            rows.forEach { (section, row) ->
                InfoLine(row.optString("name", section), "${row.optString("ip")} · ${row.optString("mac")}")
                TextButton(onClick = { store.runAction {
                    store.deleteConfig("dhcp", section); store.commitConfig("dhcp")
                    store.call("rc", "init", JSONObject().put("name", "dnsmasq").put("action", "restart"))
                    store.loadStaticLeases()
                } }) { Text("Delete lease") }
            }
        } }
    }
}

@Composable
private fun WanDnsScreen(store: RouterStore) {
    var peerDns by remember { mutableStateOf(true) }
    var dns by remember { mutableStateOf("") }
    LaunchedEffect(Unit) {
        store.runAction {
            val wan = store.getConfig("network").optJSONObject("wan") ?: JSONObject()
            peerDns = wan.optString("peerdns", "1") != "0"
            dns = stringList(wan.opt("dns")).joinToString(" ")
        }
    }
    Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PulseCard("WAN Upstream DNS") {
            SwitchRow("Use ISP peer DNS", peerDns) { peerDns = it }
            TextFieldValue("Custom DNS (space separated)", dns) { dns = it }
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                listOf("Cloudflare" to "1.1.1.1 1.0.0.1", "Google" to "8.8.8.8 8.8.4.4", "Quad9" to "9.9.9.9 149.112.112.112").forEach { (label, value) ->
                    TextButton(onClick = { peerDns = false; dns = value }) { Text(label) }
                }
            }
            Button(onClick = { store.runAction {
                val servers = dns.split(Regex("[,\\s]+")).filter(String::isNotBlank)
                store.setConfig("network", "wan", JSONObject().put("peerdns", if (peerDns) "1" else "0").put("dns", JSONArray(servers)))
                store.commitConfig("network")
                store.exec("/sbin/ifup", listOf("wan"))
                store.showBanner("WAN DNS updated")
            } }) { Text("Save & Apply WAN DNS") }
        }
    }
}

@Composable
private fun DiagnosticsScreen(store: RouterStore) {
    var host by remember { mutableStateOf(store.snapshot.dnsServers.firstOrNull() ?: "google.com") }
    Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PulseCard("Network Diagnostics") {
            TextFieldValue("Host or domain", host) { host = it }
            Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                listOf("Ping", "NSLookup", "Traceroute").forEach { type ->
                    Button(enabled = host.isNotBlank() && !store.diagnosticsRunning, onClick = { store.runDiagnostic(type, host) }) { Text(type) }
                }
            }
            if (store.diagnosticsRunning) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (store.diagnosticsOutput.isNotBlank()) Text(store.diagnosticsOutput, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun SpeedTestScreen() {
    var running by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()
    Column(Modifier.fillMaxSize().padding(14.dp)) {
        PulseCard("Cloudflare Broadband Speed Test") {
            Text("Measures internet throughput from this Android device.")
            if (result.isNotBlank()) Text(result)
            Button(enabled = !running, onClick = {
                scope.launch {
                    running = true
                    try {
                        val (down, up) = measureSpeed()
                        result = "Download: ${down.fmt(1)} Mbps · Upload: ${up.fmt(1)} Mbps"
                    } catch (e: Exception) { result = "Speed test failed: ${e.localizedMessage}" }
                    running = false
                }
            }) { Text(if (running) "Testing…" else "Run Speed Test Now") }
        }
    }
}

private suspend fun measureSpeed(): Pair<Double, Double> = withContext(Dispatchers.IO) {
    val downloadStart = System.nanoTime()
    val downConnection = URL("https://speed.cloudflare.com/__down?bytes=8000000").openConnection() as HttpURLConnection
    downConnection.connectTimeout = 10000
    downConnection.readTimeout = 20000
    val count = downConnection.inputStream.use { input -> val buffer = ByteArray(32768); var total = 0L; while (true) { val n = input.read(buffer); if (n < 0) break; total += n }; total }
    downConnection.disconnect()
    val down = count * 8.0 / ((System.nanoTime() - downloadStart) / 1e9) / 1_000_000.0
    val uploadStart = System.nanoTime()
    val upload = URL("https://speed.cloudflare.com/__up").openConnection() as HttpURLConnection
    upload.connectTimeout = 10000
    upload.readTimeout = 20000
    upload.requestMethod = "POST"
    upload.doOutput = true
    val data = ByteArray(4_000_000) { 0x41 }
    upload.outputStream.use { it.write(data) }
    upload.inputStream.use { it.readBytes() }
    upload.disconnect()
    val up = data.size * 8.0 / ((System.nanoTime() - uploadStart) / 1e9) / 1_000_000.0
    down to up
}

@Composable
private fun HealthScreen(store: RouterStore) {
    val snapshot = store.snapshot
    val checks = listOf(
        "SQM CAKE bufferbloat protection" to snapshot.sqmRunning,
        "Encrypted DNS (DoH)" to snapshot.dohRunning,
        "Network Ad Blocking" to snapshot.adblockRunning,
        "Low DNS latency (<25 ms)" to (snapshot.dnsLatencyMs > 0 && snapshot.dnsLatencyMs < 25),
        "Healthy RAM headroom" to (snapshot.memoryPercent < 80),
        "Overlay flash headroom (>3 MB)" to (snapshot.overlayFreeMb > 3),
        "Low CPU load (<${snapshot.cpuCores})" to (snapshot.load1 < snapshot.cpuCores),
        "Wi-Fi WMM enabled" to snapshot.wifiWmmEnabled
    )
    val score = checks.count { it.second } * 100 / checks.size
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item { PulseCard("Router Health Score") { Text("$score / 100", style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.Bold, color = if (score >= 80) accentColors[1] else accentColors[4]); Text("8-point diagnostic") } }
        item { PulseCard("Diagnostic Checks") { checks.forEach { (title, passed) -> InfoLine("${if (passed) "✓" else "!"} $title", if (passed) "OK" else "Review") } } }
    }
}

@Composable
private fun PackageScreen(store: RouterStore) {
    var packageName by remember { mutableStateOf("") }
    var output by remember { mutableStateOf("") }
    val packages = store.packageList?.optJSONObject("packages") ?: JSONObject()
    Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PulseCard("Package Manager (apk)") {
            Text("Writable storage free: ${store.snapshot.overlayFreeMb.fmt(1)} MB")
            TextFieldValue("Package name", packageName) { packageName = it }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { store.runAction { output = store.exec("/usr/libexec/package-manager-call", listOf("install", packageName)); store.loadPackages() } }, enabled = packageName.isNotBlank()) { Text("Install") }
                OutlinedButton(onClick = { store.runAction { output = store.exec("/usr/libexec/package-manager-call", listOf("update")); store.loadPackages() } }) { Text("Update Lists") }
            }
            if (output.isNotBlank()) Text(output, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall)
        }
        LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            items(packages.keys().asSequence().toList().sorted(), key = { it }) { name ->
                PulseCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) { Text(name, fontWeight = FontWeight.Bold); Text(packages.optString(name), style = MaterialTheme.typography.bodySmall) }
                        TextButton(onClick = { store.runAction {
                            output = store.exec("/usr/libexec/package-manager-call", listOf("remove", name)); store.loadPackages()
                        } }) { Text("Remove") }
                    }
                }
            }
        }
    }
}

@Composable
private fun ServicesToolScreen(store: RouterStore) {
    val services = store.serviceStatus ?: JSONObject()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
        items(services.jsonObjectEntries().sortedBy { it.key }, key = { it.key }) { (name, item) ->
            PulseCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(name, fontWeight = FontWeight.Bold)
                        Text("${if (item.optBoolean("enabled")) "Enabled at boot" else "Disabled"} · ${if (item.optBoolean("running")) "Running" else "Stopped"}", style = MaterialTheme.typography.bodySmall)
                    }
                    TextButton(onClick = { store.runAction { store.call("rc", "init", JSONObject().put("name", name).put("action", if (item.optBoolean("running")) "restart" else "start")); store.loadServices() } }) { Text(if (item.optBoolean("running")) "Restart" else "Start") }
                    TextButton(onClick = { store.runAction { store.call("rc", "init", JSONObject().put("name", name).put("action", "stop")); store.loadServices() } }) { Text("Stop") }
                }
            }
        }
    }
}

@Composable
private fun ProcessScreen(store: RouterStore) {
    val rows = store.processList?.optJSONArray("result") ?: JSONArray()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items((0 until rows.length()).mapNotNull { rows.optJSONObject(it) }) { row ->
            PulseCard {
                InfoLine(row.optString("COMMAND"), "PID ${row.optString("PID")} · ${row.optString("USER")}")
                InfoLine("CPU ${row.optString("%CPU")}", "RAM ${row.optString("%MEM")}")
            }
        }
    }
}

@Composable
private fun LedScreen(store: RouterStore) {
    val rows = store.ledList ?: JSONObject()
    Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
        rows.jsonObjectEntries().forEach { (name, led) -> PulseCard { InfoLine(name, "${led.optInt("brightness")} / ${led.optInt("max_brightness", 255)}") } }
    }
}

@Composable
private fun UciEditorScreen(store: RouterStore) {
    var config by remember { mutableStateOf("network") }
    val configs = listOf("network", "wireless", "firewall", "dhcp", "sqm", "adblock-fast", "https-dns-proxy", "system")
    Column(Modifier.fillMaxSize()) {
        DropField("UCI config", config, configs) { config = it; store.loadConfig(it) }
        val sections = store.uciSections ?: JSONObject()
        LazyColumn(contentPadding = PaddingValues(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            sections.jsonObjectEntries().forEach { (section, values) ->
                item(key = "$config.$section") {
                    PulseCard("$section (${values.optString(".type", "section")})") {
                        values.keys().asSequence().filterNot { it.startsWith(".") }.forEach { key ->
                            val value = values.opt(key)
                            var edited by remember(config, section, key, value) { mutableStateOf(value.toString()) }
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                OutlinedTextField(edited, { edited = it }, Modifier.weight(1f), label = { Text(key) }, singleLine = true)
                                TextButton(onClick = { store.runAction {
                                    store.setConfig(config, section, JSONObject().put(key, edited))
                                    store.applyConfig()
                                    store.loadConfig(config)
                                    store.showBanner("Saved $config.$section.$key")
                                } }) { Text("Save") }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LogsScreen(store: RouterStore) {
    var query by remember { mutableStateOf("") }
    Column(Modifier.fillMaxSize().padding(14.dp)) {
        OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), label = { Text("Filter logs") })
        TextButton(onClick = store::refreshLogs) { Text("Refresh Logs") }
        val lines = store.kernelLogs.lines().filter { query.isBlank() || it.contains(query, true) }
        Text(lines.joinToString("\n").ifBlank { "No logs loaded." }, Modifier.fillMaxSize().verticalScroll(rememberScrollState()), fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
private fun RebootScreen(store: RouterStore) {
    var confirm by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        PulseCard("Reboot Router") {
            Text("Wi-Fi and internet will disconnect for a short time while OpenWrt restarts.")
            Button(onClick = { confirm = true }) { Text("Reboot Router") }
        }
    }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false },
        title = { Text("Reboot router?") },
        text = { Text("Are you sure you want to restart OpenWrt?") },
        confirmButton = { TextButton(onClick = { confirm = false; store.runAction { store.call("rpc-sys", "reboot"); store.showBanner("Router rebooting…") } }) { Text("Reboot") } },
        dismissButton = { TextButton(onClick = { confirm = false }) { Text("Cancel") } }
    )
}

@Composable
private fun SwitchRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
        Switch(checked, onChange)
    }
}

@Composable
private fun TextFieldValue(label: String, value: String, numeric: Boolean = false, secret: Boolean = false, onChange: (String) -> Unit) {
    OutlinedTextField(
        value,
        onChange,
        Modifier.fillMaxWidth(),
        label = { Text(label) },
        singleLine = true,
        visualTransformation = if (secret) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = if (numeric) androidx.compose.ui.text.input.KeyboardType.Number else androidx.compose.ui.text.input.KeyboardType.Text)
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DropField(label: String, selected: String, options: List<String>, onSelected: (String) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(expanded = expanded, onExpandedChange = { expanded = it }) {
        OutlinedTextField(
            selected,
            {},
            Modifier.fillMaxWidth().menuAnchor(),
            readOnly = true,
            label = { Text(label) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded) }
        )
        ExposedDropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            options.forEach { option ->
                DropdownMenuItem(text = { Text(option) }, onClick = { onSelected(option); expanded = false })
            }
        }
    }
}

private fun wifiQr(ssid: String, password: String): Bitmap? = try {
    fun escaped(value: String) = value.replace("\\", "\\\\").replace(";", "\\;").replace(",", "\\,").replace(":", "\\:")
    val matrix = QRCodeWriter().encode(
        "WIFI:T:WPA;S:${escaped(ssid)};P:${escaped(password)};;",
        BarcodeFormat.QR_CODE,
        480,
        480
    )
    Bitmap.createBitmap(matrix.width, matrix.height, Bitmap.Config.ARGB_8888).apply {
        for (x in 0 until matrix.width) for (y in 0 until matrix.height) {
            setPixel(x, y, if (matrix[x, y]) android.graphics.Color.BLACK else android.graphics.Color.WHITE)
        }
    }
} catch (_: Exception) { null }

internal fun JSONObject.jsonObjectEntries(): List<Map.Entry<String, JSONObject>> {
    val result = mutableListOf<Map.Entry<String, JSONObject>>()
    val keys = keys()
    while (keys.hasNext()) {
        val key = keys.next()
        val value = optJSONObject(key) ?: continue
        result += java.util.AbstractMap.SimpleImmutableEntry(key, value)
    }
    return result
}

private fun stringList(value: Any?): List<String> = when (value) {
    is JSONArray -> (0 until value.length()).mapNotNull { value.optString(it).takeIf(String::isNotBlank) }
    is String -> value.takeIf(String::isNotBlank)?.let(::listOf) ?: emptyList()
    else -> emptyList()
}

internal fun Double.fmt(decimals: Int): String = String.format(Locale.getDefault(), "%.${decimals}f", this)
internal fun rate(mbps: Double): String = if (mbps >= 1.0) "${mbps.fmt(1)} Mbps" else "${(mbps * 125).fmt(0)} KB/s"
internal fun bytes(value: Long): String = when {
    value >= 1_073_741_824L -> "${(value / 1_073_741_824.0).fmt(2)} GB"
    value >= 1_048_576L -> "${(value / 1_048_576.0).fmt(1)} MB"
    else -> "${(value / 1024.0).fmt(0)} KB"
}
internal fun RouterSnapshot.memoryTotalMb() = memoryTotal / 1048576.0
internal fun RouterSnapshot.memoryUsedMb() = (memoryTotal - memoryAvailable).coerceAtLeast(0) / 1048576.0
