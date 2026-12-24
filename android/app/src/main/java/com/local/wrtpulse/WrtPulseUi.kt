package com.local.wrtpulse

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

internal val accentColors = listOf(
    androidx.compose.ui.graphics.Color(0xFF69A7FF),
    androidx.compose.ui.graphics.Color(0xFF61D8A7),
    androidx.compose.ui.graphics.Color(0xFF49D5D5),
    androidx.compose.ui.graphics.Color(0xFFB88CFF),
    androidx.compose.ui.graphics.Color(0xFFFFB45C),
    androidx.compose.ui.graphics.Color(0xFFFF6B78)
)

@Composable
@OptIn(ExperimentalMaterial3Api::class)
fun WrtPulseRoot(store: RouterStore, unlocked: Boolean, requestUnlock: () -> Unit) {
    var page by remember { mutableStateOf<String?>(null) }
    var showRouterEditor by remember { mutableStateOf(false) }
    var showRouterList by remember { mutableStateOf(false) }
    var selectedDevice by remember { mutableStateOf<RouterDevice?>(null) }
    var locked by remember(store.activeProfileId) { mutableStateOf(store.activeProfile.requireBiometric) }

    BackHandler(enabled = page != null || selectedDevice != null || showRouterEditor || showRouterList) {
        when {
            selectedDevice != null -> selectedDevice = null
            showRouterEditor -> showRouterEditor = false
            showRouterList -> showRouterList = false
            page != null -> page = null
        }
    }

    LaunchedEffect(store.hasRouter, locked, unlocked) {
        if (store.hasRouter && (!locked || unlocked) && store.snapshot.route == "Offline" && store.snapshot.error == null) {
            store.connectAndPoll()
        }
    }
    LaunchedEffect(store.activeProfileId, store.activeProfile.requireBiometric) {
        locked = store.activeProfile.requireBiometric
        if (locked) requestUnlock()
    }

    if (!store.hasRouter) {
        RouterEditorDialog(store, existing = null, onDismiss = {}, forceVisible = true)
        return
    }
    if (locked && !unlocked) {
        Column(
            Modifier.fillMaxSize().padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center
        ) {
            Text("〰", fontSize = 58.sp, color = MaterialTheme.colorScheme.primary)
            Text("WrtPulse", style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold)
            Text("OpenWrt Control Center", color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(20.dp))
            Button(onClick = requestUnlock) { Text("Unlock with biometrics") }
        }
        return
    }

    val title = page ?: when (store.activeTab) {
        AppTab.OVERVIEW -> "Overview"
        AppTab.REALTIME -> "Realtime"
        AppTab.DEVICES -> "Connected Devices"
        AppTab.SERVICES -> "Services"
        AppTab.SETTINGS -> "Settings"
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Column {
                        Text(title)
                        if (page == null && store.activeTab == AppTab.OVERVIEW) {
                            Text(store.activeProfile.displayName, style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                },
                navigationIcon = {
                    if (page != null) {
                        TextButton(onClick = { page = null }) { Text("‹") }
                    }
                },
                actions = {
                    if (page == null && store.activeTab == AppTab.OVERVIEW) {
                        TextButton(onClick = { showRouterList = true }) { Text("Routers") }
                    }
                    TextButton(onClick = {
                        if (page == null) store.refresh()
                        else when (page) {
                            "SQM CAKE QoS" -> store.loadSqm()
                            "Wi-Fi Settings" -> store.loadWifi()
                            "AdBlock-Fast & DoH" -> store.loadDnsConfig()
                            "Port Forwarding" -> store.loadPortForwards()
                            "DHCP & Static Leases" -> store.loadStaticLeases()
                            "Startup Services" -> store.loadServices()
                            "Running Processes" -> store.loadProcesses()
                            "LED Status" -> store.loadLeds()
                            "Kernel Logs" -> store.refreshLogs()
                            else -> store.refresh()
                        }
                    }) { Text("↻") }
                }
            )
        },
        bottomBar = {
            if (page == null && selectedDevice == null) {
                NavigationBar {
                    AppTab.entries.forEach { tab ->
                        NavigationBarItem(
                            selected = store.activeTab == tab,
                            onClick = { store.activeTab = tab },
                            icon = { Text(tab.label.take(1), fontWeight = FontWeight.Bold) },
                            label = { Text(tab.label, maxLines = 1) }
                        )
                    }
                }
            }
        }
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding)) {
            when {
                selectedDevice != null -> DeviceDetail(store, selectedDevice!!, onClose = { selectedDevice = null })
                page != null -> ToolPage(store, page!!, onOpen = { page = it })
                store.activeTab == AppTab.OVERVIEW -> OverviewScreen(store, onOpen = { page = it }, onRouters = { showRouterList = true })
                store.activeTab == AppTab.REALTIME -> RealtimeScreen(store)
                store.activeTab == AppTab.DEVICES -> DevicesScreen(store, onSelect = { selectedDevice = it }, onOpen = { page = it })
                store.activeTab == AppTab.SERVICES -> ServicesScreen(onOpen = { page = it })
                else -> SettingsScreen(store, onOpenRouterList = { showRouterList = true })
            }
            val message = store.snapshot.error ?: store.snapshot.banner
            if (message != null) {
                Surface(
                    modifier = Modifier.align(Alignment.TopCenter).padding(10.dp),
                    color = if (store.snapshot.error != null) MaterialTheme.colorScheme.errorContainer else MaterialTheme.colorScheme.primaryContainer,
                    shape = RoundedCornerShape(14.dp),
                    shadowElevation = 6.dp
                ) {
                    Text(message, Modifier.padding(horizontal = 14.dp, vertical = 10.dp), style = MaterialTheme.typography.bodySmall)
                }
            }
        }
    }

    if (showRouterEditor) RouterEditorDialog(store, existing = null, onDismiss = { showRouterEditor = false })
    if (showRouterList) RouterListDialog(
        store,
        onDismiss = { showRouterList = false },
        onAdd = { showRouterList = false; showRouterEditor = true }
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun OverviewScreen(store: RouterStore, onOpen: (String) -> Unit, onRouters: () -> Unit) {
    val s = store.snapshot
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 8.dp, bottom = 20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        item {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                MetricCard("CPU", "${s.cpuPercent.fmt(0)}%", "${s.cpuCores} cores · load ${s.load1.fmt(2)}", 0)
                MetricCard("Memory", "${s.memoryPercent.fmt(0)}%", "${s.memoryUsedMb().fmt(0)} / ${s.memoryTotalMb().fmt(0)} MB", 1)
            }
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                MetricCard("Connections", "${s.connectionCount}", "${(s.connectionCount * 100.0 / s.maxConnections.coerceAtLeast(1)).fmt(1)}% of limit", 2)
                MetricCard("Devices", "${s.devices.count { it.online }}", "Online devices", 3)
            }
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                val wan = s.interfaces.firstOrNull { it.name == "wan" }
                MetricCard("Download", rate(wan?.downloadMbps ?: 0.0), "Upload ${rate(wan?.uploadMbps ?: 0.0)}", 4)
                MetricCard("Latency", if (s.dnsLatencyMs > 0) "${s.dnsLatencyMs.fmt(0)} ms" else "—", s.dnsServers.firstOrNull() ?: "No WAN DNS", 5)
            }
        }
        item {
            PulseCard("At a Glance") {
                InfoLine("WAN IP", s.wanIp.ifBlank { "—" })
                InfoLine("Uptime", s.uptimeText)
                InfoLine("Connection", s.route)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    StatusChip("SQM CAKE", s.sqmRunning)
                    if (s.dohInstalled) StatusChip("DoH", s.dohRunning)
                    if (s.adblockInstalled) StatusChip("AdBlock", s.adblockRunning)
                }
            }
        }
        item {
            PulseCard("System Info") {
                InfoLine("Hostname", s.hostName)
                InfoLine("Model", s.model)
                InfoLine("Processor", s.processor)
                InfoLine("Firmware", "OpenWrt ${s.firmware}".trim())
                InfoLine("Kernel", s.kernel)
                InfoLine("Load", "${s.load1.fmt(2)}, ${s.load5.fmt(2)}, ${s.load15.fmt(2)}")
            }
        }
        item {
            PulseCard("Network Ports") {
                s.interfaces.forEach { iface ->
                    InfoLine(iface.name, "${if (iface.isUp) "UP" else "DOWN"} · ↓ ${bytes(iface.rxBytes)} · ↑ ${bytes(iface.txBytes)}")
                }
                if (s.interfaces.isEmpty()) Text("Waiting for interface telemetry…", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        item {
            PulseCard("Wi-Fi & Management") {
                Text("Configure wireless radios, guest Wi-Fi, or scan nearby channels.")
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { onOpen("Wi-Fi Settings") }) { Text("Wi-Fi Settings") }
                    OutlinedButton(onClick = { onOpen("Wi-Fi Channel Analyzer") }) { Text("Scan Channels") }
                }
            }
        }
        item {
            PulseCard("Storage") {
                val total = s.overlayTotal / 1048576.0
                val free = s.overlayFreeMb
                InfoLine("Writable layer", "${(total - free).coerceAtLeast(0.0).fmt(1)} / ${total.fmt(1)} MB used")
                LinearProgressIndicator(
                    progress = { if (total > 0) ((total - free) / total).toFloat().coerceIn(0f, 1f) else 0f },
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }
        item {
            PulseCard("Quick Actions") {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = { store.runAction { store.exec("/sbin/wifi", listOf("reload")); store.showBanner("Wi-Fi reloading…") } }) { Text("Reload Wi-Fi") }
                    Button(onClick = { store.runAction { store.exec("/sbin/ifup", listOf("wan")); store.showBanner("WAN restarted") } }) { Text("Restart WAN") }
                    Button(onClick = { store.runAction { store.call("rc", "init", JSONObject().put("name", "dnsmasq").put("action", "restart")); store.showBanner("DNS cache flushed") } }) { Text("Flush DNS") }
                    Button(onClick = { onOpen("Reboot Router") }) { Text("Reboot") }
                }
            }
        }
    }
}

@Composable
private fun RowScope.MetricCard(title: String, value: String, subtitle: String, tintIndex: Int) {
    val tint = accentColors[tintIndex % accentColors.size]
    Surface(
        modifier = Modifier.weight(1f),
        color = tint.copy(alpha = 0.10f),
        shape = RoundedCornerShape(18.dp),
        border = androidx.compose.foundation.BorderStroke(1.dp, tint.copy(alpha = .22f))
    ) {
        Column(Modifier.padding(13.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text(title, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(value, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = tint, maxLines = 1)
            Text(subtitle, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
        }
    }
}

@Composable
private fun RealtimeScreen(store: RouterStore) {
    var mode by remember { mutableIntStateOf(0) }
    var window by remember { mutableIntStateOf(30) }
    val samples = store.snapshot.history.takeLast(window)
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        item {
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                listOf("Traffic", "Connections", "System").forEachIndexed { index, label ->
                    SegmentedButton(selected = mode == index, onClick = { mode = index }, shape = SegmentedButtonDefaults.itemShape(index, 3)) {
                        Text(label)
                    }
                }
            }
        }
        if (mode == 0) {
            item {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                    store.snapshot.interfaces.forEach { iface ->
                        FilterChip(
                            selected = store.selectedTrafficInterface == iface.name,
                            onClick = { store.selectedTrafficInterface = iface.name; store.refresh() },
                            label = { Text(iface.name) }
                        )
                    }
                }
            }
            item {
                PulseCard("Live Traffic") {
                    val latest = samples.lastOrNull()
                    InfoLine("Download", rate(latest?.downloadMbps ?: 0.0))
                    InfoLine("Upload", rate(latest?.uploadMbps ?: 0.0))
                    InfoLine("Total received", bytes(store.snapshot.interfaces.firstOrNull { it.name == store.selectedTrafficInterface }?.rxBytes ?: 0))
                    LineChart(samples.map { it.downloadMbps }, accentColors[1], samples.map { it.uploadMbps })
                    PeriodButtons(window) { window = it }
                }
            }
            item {
                PulseCard("Top Devices Right Now") {
                    val active = store.snapshot.devices.sortedByDescending { it.downloadKbps + it.uploadKbps }.take(5)
                    if (active.isEmpty()) Text("No connected devices reported yet.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    active.forEach { InfoLine(it.name, "${it.ip} · ${it.connections} connections") }
                }
            }
        } else if (mode == 1) {
            item {
                PulseCard("Connections") {
                    InfoLine("TCP", "${samples.lastOrNull()?.tcp ?: 0}")
                    InfoLine("UDP", "${samples.lastOrNull()?.udp ?: 0}")
                    InfoLine("Other", "${samples.lastOrNull()?.other ?: 0}")
                    LineChart(samples.map { it.tcp.toDouble() }, accentColors[0], samples.map { it.udp.toDouble() })
                    PeriodButtons(window) { window = it }
                }
            }
            item {
                PulseCard("Top Connections by Traffic") {
                    InfoLine("Current total", "${store.snapshot.connectionCount} active")
                    store.snapshot.topFlows.forEach { flow ->
                        InfoLine("${flow.protocol} · ${flow.source} → ${flow.destination}", bytes(flow.bytes))
                    }
                    if (store.snapshot.topFlows.isEmpty()) Text("No active flows reported.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        } else {
            item {
                PulseCard("System Usage") {
                    InfoLine("CPU", "${store.snapshot.cpuPercent.fmt(0)}%")
                    InfoLine("Memory", "${store.snapshot.memoryPercent.fmt(0)}%")
                    InfoLine("Load average", "${store.snapshot.load1.fmt(2)} · ${store.snapshot.load5.fmt(2)} · ${store.snapshot.load15.fmt(2)}")
                    LineChart(samples.map { it.cpuPercent }, accentColors[2], samples.map { it.memoryPercent })
                    PeriodButtons(window) { window = it }
                }
            }
        }
    }
}

@Composable
private fun PeriodButtons(window: Int, onSelect: (Int) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(20 to "1m", 40 to "5m", 60 to "15m").forEach { (value, label) ->
            FilterChip(selected = window == value, onClick = { onSelect(value) }, label = { Text(label) })
        }
    }
}

@Composable
private fun LineChart(primary: List<Double>, color: androidx.compose.ui.graphics.Color, secondary: List<Double> = emptyList()) {
    Canvas(Modifier.fillMaxWidth().height(170.dp)) {
        val maxValue = (primary + secondary).maxOrNull()?.coerceAtLeast(1.0) ?: 1.0
        val minValue = (primary + secondary).minOrNull()?.coerceAtMost(0.0) ?: 0.0
        fun drawSeries(values: List<Double>, lineColor: androidx.compose.ui.graphics.Color) {
            if (values.size < 2) return
            val span = (maxValue - minValue).coerceAtLeast(1.0)
            val path = androidx.compose.ui.graphics.Path()
            values.forEachIndexed { index, value ->
                val x = size.width * index / (values.size - 1)
                val y = size.height - ((value - minValue) / span * size.height).toFloat()
                if (index == 0) path.moveTo(x, y) else path.lineTo(x, y)
            }
            drawPath(path, lineColor, style = Stroke(width = 3.dp.toPx(), cap = StrokeCap.Round))
        }
        drawSeries(primary, color)
        drawSeries(secondary, accentColors[0])
    }
}

@Composable
private fun DevicesScreen(store: RouterStore, onSelect: (RouterDevice) -> Unit, onOpen: (String) -> Unit) {
    var search by remember { mutableStateOf("") }
    var filter by remember { mutableIntStateOf(0) }
    var sort by remember { mutableIntStateOf(0) }
    val devices = store.snapshot.devices.filter { device ->
        (filter == 2 || (filter == 0 && device.online) || (filter == 1 && !device.online)) &&
            (search.isBlank() || listOf(device.name, device.ip, device.mac, device.vendor).any { it.contains(search, true) })
    }.let { rows ->
        when (sort) {
            1 -> rows.sortedByDescending { it.downloadKbps + it.uploadKbps }
            2 -> rows.sortedByDescending { it.connections }
            else -> rows
        }
    }
    Column(Modifier.fillMaxSize()) {
        OutlinedTextField(search, { search = it }, Modifier.fillMaxWidth().padding(horizontal = 14.dp), label = { Text("Search name, IP, MAC, vendor") }, singleLine = true)
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 10.dp)) {
            listOf("Online ${store.snapshot.devices.count { it.online }}", "Offline ${store.snapshot.devices.count { !it.online }}", "All ${store.snapshot.devices.size}").forEachIndexed { index, label ->
                FilterChip(selected = filter == index, onClick = { filter = index }, label = { Text(label) }, modifier = Modifier.padding(horizontal = 3.dp))
            }
        }
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 10.dp)) {
            listOf("Default", "Speed", "Connections").forEachIndexed { index, label ->
                FilterChip(selected = sort == index, onClick = { sort = index }, label = { Text(label) }, modifier = Modifier.padding(horizontal = 3.dp))
            }
            TextButton(onClick = { onOpen("Wi-Fi Settings") }) { Text("Wi-Fi") }
            TextButton(onClick = { onOpen("Wi-Fi Channel Analyzer") }) { Text("Scan") }
        }
        LazyColumn(contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
            items(devices, key = { it.mac }) { device ->
                PulseCard(onClick = { onSelect(device) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(38.dp).background(if (device.blocked) accentColors[5].copy(alpha = .18f) else accentColors[0].copy(alpha = .15f), RoundedCornerShape(11.dp)), contentAlignment = Alignment.Center) {
                            Text(if (device.online) "●" else "○", color = if (device.online) accentColors[1] else MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Spacer(Modifier.width(10.dp))
                        Column(Modifier.weight(1f)) {
                            Text(device.name, fontWeight = FontWeight.Bold)
                            Text("${device.ip} · ${device.vendor}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text("${device.mac} · ${device.ssid} · ${device.connections} conns", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Text(if (device.online) "Online" else "Offline", color = if (device.online) accentColors[1] else MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.labelSmall)
                    }
                }
            }
            if (devices.isEmpty()) item { Text("No devices match this filter.", Modifier.padding(12.dp), color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
    }
}

@Composable
private fun DeviceDetail(store: RouterStore, device: RouterDevice, onClose: () -> Unit) {
    var newName by remember { mutableStateOf(device.name) }
    var newIp by remember { mutableStateOf(device.ip) }
    var domain by remember { mutableStateOf("") }
    var startTime by remember { mutableStateOf("23:00:00") }
    var stopTime by remember { mutableStateOf("07:00:00") }
    val scope = rememberCoroutineScope()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item {
            PulseCard("Device Information") {
                InfoLine("IP Address", device.ip)
                InfoLine("MAC Address", device.mac)
                InfoLine("Vendor", device.vendor)
                InfoLine("Band / SSID", "${device.band} · ${device.ssid}")
                InfoLine("Wi-Fi Signal", device.signalDbm?.let { "$it dBm" } ?: "—")
                InfoLine("Active Connections", "${device.connections}")
                InfoLine("Live download / upload", "${device.downloadKbps.fmt(0)} / ${device.uploadKbps.fmt(0)} Kbps")
            }
        }
        item {
            PulseCard("Device Management") {
                OutlinedTextField(newName, { newName = it }, Modifier.fillMaxWidth(), label = { Text("Device name") }, singleLine = true)
                Button(onClick = {
                    scope.launch {
                        store.runAction {
                            val dhcp = store.getConfig("dhcp")
                            var found: String? = null
                            dhcp.keys().forEach { key -> if (dhcp.optJSONObject(key)?.optString("mac").equals(device.mac, true)) found = key }
                            val values = JSONObject().put("name", newName).put("ip", device.ip).put("mac", device.mac)
                            if (found != null) store.setConfig("dhcp", found!!, values) else store.addConfig("dhcp", "host", values)
                            store.commitConfig("dhcp")
                            store.call("rc", "init", JSONObject().put("name", "dnsmasq").put("action", "restart"))
                            store.showBanner("Device renamed")
                        }
                    }
                }) { Text("Save Name") }
                OutlinedTextField(newIp, { newIp = it }, Modifier.fillMaxWidth(), label = { Text("Pinned static IP") }, singleLine = true)
                Button(onClick = {
                    store.runAction {
                        val dhcp = store.getConfig("dhcp")
                        val section = dhcp.keys().asSequence().firstOrNull { dhcp.optJSONObject(it)?.optString("mac").equals(device.mac, true) }
                        val values = JSONObject().put("name", newName).put("ip", newIp).put("mac", device.mac)
                        if (section == null) store.addConfig("dhcp", "host", values) else store.setConfig("dhcp", section, values)
                        store.commitConfig("dhcp")
                        store.call("rc", "init", JSONObject().put("name", "dnsmasq").put("action", "restart"))
                        store.showBanner("Static address saved")
                    }
                }) { Text("Pin Static IP") }
                if (device.interfaceName.isNotBlank()) OutlinedButton(onClick = {
                    store.runAction { store.call("hostapd.${device.interfaceName}", "del_client", JSONObject().put("addr", device.mac.lowercase()).put("reason", 5).put("deauth", true).put("ban_time", 10000)) }
                }) { Text("Kick / Reconnect Wi-Fi") }
                OutlinedButton(onClick = {
                    store.runAction {
                        val name = "WrtPulseBlock_${device.mac.replace(":", "")}"
                        val firewall = store.getConfig("firewall")
                        val existing = firewall.keys().asSequence().firstOrNull { firewall.optJSONObject(it)?.optString("name") == name }
                        if (existing != null) store.deleteConfig("firewall", existing)
                        else store.addConfig("firewall", "rule", JSONObject().put("name", name).put("src", "lan").put("dest", "wan").put("src_mac", device.mac).put("target", "REJECT"))
                        store.commitConfig("firewall")
                        store.call("rc", "init", JSONObject().put("name", "firewall").put("action", "restart"))
                    }
                }) { Text(if (device.blocked) "Unblock Internet" else "Block Internet") }
            }
        }
        item {
            PulseCard("Time Control (Router Time)") {
                OutlinedTextField(startTime, { startTime = it }, label = { Text("Start (HH:MM:SS)") }, singleLine = true)
                OutlinedTextField(stopTime, { stopTime = it }, label = { Text("Stop (HH:MM:SS)") }, singleLine = true)
                Button(onClick = { store.runAction {
                    store.addConfig("firewall", "rule", JSONObject()
                        .put("name", "WrtPulseTime_${device.mac.replace(":", "")}")
                        .put("src", "lan").put("dest", "wan").put("src_mac", device.mac)
                        .put("start_time", startTime).put("stop_time", stopTime).put("target", "REJECT"))
                    store.commitConfig("firewall")
                    store.call("rc", "init", JSONObject().put("name", "firewall").put("action", "restart"))
                } }) { Text("Save Curfew") }
            }
        }
        item {
            PulseCard("Block Website / App Domain") {
                OutlinedTextField(domain, { domain = it }, Modifier.fillMaxWidth(), label = { Text("e.g. tiktok.com") }, singleLine = true)
                Button(onClick = { store.runAction {
                    val config = store.getConfig("adblock-fast").optJSONObject("config") ?: JSONObject()
                    val domains = config.optJSONArray("blocked_domain") ?: JSONArray()
                    val updated = (0 until domains.length()).map { domains.optString(it) }.toMutableList()
                    if (domain.isNotBlank() && domain !in updated) updated += domain.lowercase()
                    store.setConfig("adblock-fast", "config", JSONObject().put("blocked_domain", JSONArray(updated)))
                    store.commitConfig("adblock-fast")
                    store.call("luci.adblock-fast", "setInitAction", JSONObject().put("name", "adblock-fast").put("action", "reload"))
                } }, enabled = domain.isNotBlank()) { Text("Block Domain") }
                OutlinedButton(onClick = onClose) { Text("Done") }
            }
        }
    }
}

@Composable
private fun ServicesScreen(onOpen: (String) -> Unit) {
    val groups = listOf(
        "Network" to listOf("Firewall & Port Forwarding", "DHCP & Static Leases", "WAN DNS Settings", "Network Diagnostics", "Broadband Speed Test", "Network Health Check"),
        "Internet Management" to listOf("SQM CAKE QoS", "AdBlock-Fast & DoH"),
        "Wireless Extensions" to listOf("Wi-Fi Channel Analyzer", "Wi-Fi Settings", "Guest Wi-Fi & QR Poster"),
        "System" to listOf("Package Manager (apk)", "Startup Services", "Running Processes", "LED Status", "Universal UCI Editor", "System / Kernel Logs")
    )
    var expanded by remember { mutableStateOf(setOf("Network", "Internet Management", "System")) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        groups.forEach { (title, items) ->
            item {
                PulseCard(onClick = { expanded = if (title in expanded) expanded - title else expanded + title }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                        Text("${items.size}  ${if (title in expanded) "⌄" else "›"}", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (title in expanded) {
                        items.forEach { name ->
                            HorizontalDivider(Modifier.padding(vertical = 3.dp))
                            Row(
                                Modifier.fillMaxWidth().clickable { onOpen(name) }.padding(vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(name, fontWeight = FontWeight.SemiBold)
                                    Text(serviceDescription(name), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                Text("›", color = MaterialTheme.colorScheme.primary)
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun serviceDescription(name: String): String = when (name) {
    "SQM CAKE QoS" -> "Bufferbloat control, bandwidth limits and fairness"
    "AdBlock-Fast & DoH" -> "Blocklists, domain controls and encrypted DNS"
    "Wi-Fi Settings" -> "Radios, SSIDs, channels, security and QR sharing"
    "Wi-Fi Channel Analyzer" -> "Scan nearby channels and interference"
    "Guest Wi-Fi & QR Poster" -> "Create an isolated guest wireless network"
    "Universal UCI Editor" -> "Edit router configuration with rollback"
    "Network Diagnostics" -> "Ping, NSLookup and traceroute"
    else -> "OpenWrt router management"
}

@Composable
private fun SettingsScreen(store: RouterStore, onOpenRouterList: () -> Unit) {
    var showRebootConfirm by remember { mutableStateOf(false) }
    val profile = store.activeProfile
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item {
            PulseCard("General") {
                SettingSwitch("Auto Refresh", profile.autoRefresh) { store.updateProfile(profile.copy(autoRefresh = it)) }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Refresh interval", Modifier.weight(1f))
                    listOf(2, 3, 5, 10).forEach { seconds ->
                        FilterChip(profile.refreshSeconds == seconds, { store.updateProfile(profile.copy(refreshSeconds = seconds)) }, label = { Text("${seconds}s") }, modifier = Modifier.padding(start = 3.dp))
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Appearance", Modifier.weight(1f))
                    listOf("dark", "system", "light").forEach { value ->
                        FilterChip(profile.appearance == value, { store.updateProfile(profile.copy(appearance = value)) }, label = { Text(value.replaceFirstChar(Char::uppercase)) }, modifier = Modifier.padding(start = 3.dp))
                    }
                }
                SettingSwitch("Biometric Lock", profile.requireBiometric) { store.updateProfile(profile.copy(requireBiometric = it)) }
            }
        }
        item {
            PulseCard("Current Router") {
                InfoLine("Name", profile.displayName)
                InfoLine("LAN host", profile.lanHost.ifBlank { "—" })
                InfoLine("Tailscale host", profile.tailscaleHost.ifBlank { "Not set" })
                InfoLine("Route", store.snapshot.route)
                Button(onClick = onOpenRouterList) { Text("Switch / Manage Routers (${store.profiles.size})") }
            }
        }
        item {
            PulseCard("Actions") {
                OutlinedButton(onClick = { showRebootConfirm = true }) { Text("Reboot Router", color = MaterialTheme.colorScheme.error) }
            }
        }
    }
    if (showRebootConfirm) AlertDialog(
        onDismissRequest = { showRebootConfirm = false },
        title = { Text("Reboot router?") },
        text = { Text("Wi-Fi and internet will disconnect while OpenWrt restarts.") },
        confirmButton = {
            TextButton(onClick = {
                showRebootConfirm = false
                store.runAction { store.call("rpc-sys", "reboot"); store.showBanner("Router rebooting…") }
            }) { Text("Reboot", color = MaterialTheme.colorScheme.error) }
        },
        dismissButton = { TextButton(onClick = { showRebootConfirm = false }) { Text("Cancel") } }
    )
}

@Composable
private fun SettingSwitch(label: String, checked: Boolean, onCheckedChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f))
        Switch(checked, onCheckedChange)
    }
}

@Composable
internal fun PulseCard(
    title: String? = null,
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    Surface(
        modifier = modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier),
        color = MaterialTheme.colorScheme.surface,
        shape = RoundedCornerShape(18.dp),
        tonalElevation = 2.dp
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (title != null) Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
            content()
        }
    }
}

@Composable
internal fun InfoLine(label: String, value: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value.ifBlank { "—" }, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun StatusChip(label: String, active: Boolean) {
    AssistChip(
        onClick = {},
        label = { Text("$label · ${if (active) "On" else "Off"}", style = MaterialTheme.typography.labelSmall) },
        colors = AssistChipDefaults.assistChipColors(
            labelColor = if (active) accentColors[1] else MaterialTheme.colorScheme.onSurfaceVariant
        )
    )
}

