import Foundation

enum UbusError: LocalizedError {
    case invalidURL
    case authFailed
    case accessDenied(String)
    case invalidResponse
    case rpcError(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid router host or URL."
        case .authFailed: return "Invalid username or password."
        case .accessDenied(let detail): return "Router denied access (\(detail))."
        case .invalidResponse: return "Unexpected response from router."
        case .rpcError(let code, let msg): return "uBus (\(code)): \(msg)"
        }
    }
}

/// Native OpenWrt /ubus JSON-RPC 2.0 client using ONLY whitelisted rpcd methods.
actor UbusClient {
    private var profile: RouterProfile
    private var password: String
    private var token = "00000000000000000000000000000000"
    private var activeHost = ""
    private(set) var activeRoute: ConnectionRoute = .disconnected
    private var requestId = 1
    private let session: URLSession

    init(profile: RouterProfile, password: String) {
        self.profile = profile
        self.password = password
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    func updateCredentials(profile: RouterProfile, password: String) {
        self.profile = profile
        self.password = password
        self.token = "00000000000000000000000000000000"
        self.activeHost = ""
        self.activeRoute = .disconnected
    }

    func connect() async throws -> ConnectionRoute {
        let candidates: [(String, ConnectionRoute)] = [
            (profile.lanHost, .lan),
            (profile.tailscaleHost, .tailscale)
        ].filter { !$0.0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        var lastError: Error = UbusError.invalidURL
        for (host, route) in candidates {
            do {
                let res = try await rawCall(
                    host: host,
                    token: "00000000000000000000000000000000",
                    object: "session",
                    method: "login",
                    params: [
                        "username": profile.username,
                        "password": password,
                        "timeout": 3600
                    ]
                )
                guard let newToken = res["ubus_rpc_session"] as? String, !newToken.isEmpty else {
                    throw UbusError.authFailed
                }
                self.token = newToken
                self.activeHost = host
                self.activeRoute = route
                return route
            } catch {
                lastError = error
            }
        }
        self.activeRoute = .disconnected
        throw lastError
    }

    func call(object: String, method: String, params: [String: Any] = [:]) async throws -> [String: Any] {
        if activeHost.isEmpty || token == "00000000000000000000000000000000" {
            _ = try await connect()
        }
        do {
            return try await rawCall(host: activeHost, token: token, object: object, method: method, params: params)
        } catch UbusError.accessDenied {
            // Re-login once in case session truly expired; if still denied, propagate cleanly
            _ = try await connect()
            return try await rawCall(host: activeHost, token: token, object: object, method: method, params: params)
        }
    }

    /// Executes ONLY whitelisted binaries (e.g. /bin/ping, /usr/bin/nslookup, /sbin/wifi, /usr/libexec/package-manager-call).
    func execWhitelisted(command: String, params: [String] = []) async throws -> String {
        let res = try await call(
            object: "file",
            method: "exec",
            params: ["command": command, "params": params]
        )
        let stdout = res["stdout"] as? String ?? ""
        let stderr = res["stderr"] as? String ?? ""
        return stdout.isEmpty ? stderr : stdout
    }

    // MARK: - UCI Helpers

    func uciGet(config: String) async throws -> [String: Any] {
        let res = try await call(object: "uci", method: "get", params: ["config": config])
        return res["values"] as? [String: Any] ?? [:]
    }

    func uciSet(config: String, section: String, values: [String: Any]) async throws {
        _ = try await call(object: "uci", method: "set", params: ["config": config, "section": section, "values": values])
    }

    func uciAdd(config: String, type: String, values: [String: Any]) async throws -> String {
        let res = try await call(object: "uci", method: "add", params: ["config": config, "type": type, "values": values])
        return res["section"] as? String ?? ""
    }

    func uciDelete(config: String, section: String) async throws {
        _ = try await call(object: "uci", method: "delete", params: ["config": config, "section": section])
    }

    func uciCommit(config: String) async throws {
        _ = try await call(object: "uci", method: "commit", params: ["config": config])
    }

    func uciApplyWithRollback() async throws {
        _ = try await call(object: "uci", method: "apply", params: ["rollback": true, "timeout": 90])
        _ = try await call(object: "uci", method: "confirm", params: [:])
    }

    // MARK: - JSON-RPC 2.0 Transport

    private func rawCall(
        host: String,
        token: String,
        object: String,
        method: String,
        params: [String: Any]
    ) async throws -> [String: Any] {
        let scheme = profile.useHTTPS ? "https" : "http"
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, let url = URL(string: "\(scheme)://\(cleanHost)/ubus") else {
            throw UbusError.invalidURL
        }

        requestId += 1
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": requestId,
            "method": "call",
            "params": [token, object, method, params]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UbusError.invalidResponse
        }

        if let err = json["error"] as? [String: Any] {
            let code = err["code"] as? Int ?? -1
            let msg = err["message"] as? String ?? "RPC error"
            if code == -32002 { throw UbusError.accessDenied("\(object).\(method)") }
            throw UbusError.rpcError(code, msg)
        }
        guard let resultArray = json["result"] as? [Any], let statusCode = resultArray.first as? Int else {
            throw UbusError.invalidResponse
        }
        if statusCode != 0 {
            if object == "session" && method == "login" && statusCode == 6 {
                throw UbusError.authFailed
            }
            if statusCode == 6 {
                throw UbusError.accessDenied("\(object).\(method)")
            }
            throw UbusError.rpcError(statusCode, "\(object).\(method) failed")
        }
        if resultArray.count > 1, let dict = resultArray[1] as? [String: Any] {
            return dict
        }
        return [:]
    }
}
