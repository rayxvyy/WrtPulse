package com.local.wrtpulse

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicInteger

class UbusClient(private var profile: RouterProfile, private var password: String) {
    private val requestIds = AtomicInteger(1)
    private val connectMutex = Mutex()
    @Volatile private var token = EMPTY_TOKEN
    @Volatile private var activeHost = ""
    @Volatile var activeRoute: String = "Offline"
        private set

    fun updateCredentials(newProfile: RouterProfile, newPassword: String) {
        profile = newProfile
        password = newPassword
        token = EMPTY_TOKEN
        activeHost = ""
        activeRoute = "Offline"
    }

    suspend fun connect(): String = connectMutex.withLock {
        if (activeHost.isNotEmpty() && token != EMPTY_TOKEN) return@withLock activeRoute
        val candidates = listOf(profile.lanHost to "LAN", profile.tailscaleHost to "Tailscale")
            .filter { it.first.isNotBlank() }
        var lastError: Exception = IllegalStateException("Enter a LAN or Tailscale router address.")
        for ((host, route) in candidates) {
            try {
                val response = rawCall(host, EMPTY_TOKEN, "session", "login", JSONObject()
                    .put("username", profile.username)
                    .put("password", password)
                    .put("timeout", 3600))
                val newToken = response.optString("ubus_rpc_session")
                if (newToken.isBlank()) throw IllegalStateException("Invalid username or password.")
                token = newToken
                activeHost = host
                activeRoute = route
                return@withLock route
            } catch (e: Exception) {
                lastError = e
            }
        }
        activeRoute = "Offline"
        throw lastError
    }

    suspend fun call(
        objectName: String,
        method: String,
        params: JSONObject = JSONObject()
    ): JSONObject {
        if (activeHost.isEmpty() || token == EMPTY_TOKEN) connect()
        return try {
            rawCall(activeHost, token, objectName, method, params)
        } catch (e: UbusException) {
            if (e.code != -32002 && e.code != 6) throw e
            token = EMPTY_TOKEN
            connect()
            rawCall(activeHost, token, objectName, method, params)
        }
    }

    suspend fun exec(command: String, params: List<String> = emptyList()): String {
        val response = call("file", "exec", JSONObject()
            .put("command", command)
            .put("params", JSONArray(params)))
        return response.optString("stdout").ifBlank { response.optString("stderr") }
    }

    suspend fun uciGet(config: String): JSONObject =
        call("uci", "get", JSONObject().put("config", config)).optJSONObject("values") ?: JSONObject()

    suspend fun uciSet(config: String, section: String, values: JSONObject) {
        call("uci", "set", JSONObject().put("config", config).put("section", section).put("values", values))
    }

    suspend fun uciAdd(config: String, type: String, values: JSONObject): String =
        call("uci", "add", JSONObject().put("config", config).put("type", type).put("values", values)).optString("section")

    suspend fun uciDelete(config: String, section: String) {
        call("uci", "delete", JSONObject().put("config", config).put("section", section))
    }

    suspend fun uciCommit(config: String) {
        call("uci", "commit", JSONObject().put("config", config))
    }

    suspend fun uciApply() {
        call("uci", "apply", JSONObject().put("rollback", true).put("timeout", 90))
        call("uci", "confirm")
    }

    private suspend fun rawCall(
        host: String,
        sessionToken: String,
        objectName: String,
        method: String,
        params: JSONObject
    ): JSONObject = withContext(Dispatchers.IO) {
        val cleanHost = host.trim().removePrefix("http://").removePrefix("https://").trimEnd('/')
        require(cleanHost.isNotBlank() && !cleanHost.contains('/')) { "Invalid router host or URL." }
        val scheme = if (profile.useHttps) "https" else "http"
        val connection = (URL("$scheme://$cleanHost/ubus").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 6000
            readTimeout = 6000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
        }
        try {
            val payload = JSONObject()
                .put("jsonrpc", "2.0")
                .put("id", requestIds.incrementAndGet())
                .put("method", "call")
                .put("params", JSONArray().put(sessionToken).put(objectName).put(method).put(params))
            connection.outputStream.use { it.write(payload.toString().toByteArray(Charsets.UTF_8)) }
            val stream = if (connection.responseCode in 200..299) connection.inputStream else connection.errorStream
            val response = stream?.bufferedReader()?.use { it.readText() } ?: ""
            if (connection.responseCode !in 200..299) throw IllegalStateException("Router HTTP ${connection.responseCode}.")
            val json = JSONObject(response)
            json.optJSONObject("error")?.let { error ->
                throw UbusException(error.optInt("code", -1), error.optString("message", "Router RPC error"))
            }
            val result = json.optJSONArray("result") ?: throw IllegalStateException("Unexpected response from router.")
            val status = result.optInt(0, -1)
            if (status != 0) {
                if (objectName == "session" && method == "login" && status == 6) {
                    throw IllegalStateException("Invalid username or password.")
                }
                if (status == 6) throw UbusException(status, "$objectName.$method access denied")
                throw UbusException(status, "$objectName.$method failed")
            }
            result.optJSONObject(1) ?: JSONObject()
        } finally {
            connection.disconnect()
        }
    }

    private class UbusException(val code: Int, message: String) : IllegalStateException(message)

    companion object {
        private const val EMPTY_TOKEN = "00000000000000000000000000000000"
    }
}
