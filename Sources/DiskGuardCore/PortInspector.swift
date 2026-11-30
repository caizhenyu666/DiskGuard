import Foundation
import Darwin
import AppKit

public enum PortAddressFamily: String, Sendable, Equatable, Hashable {
    case ipv4
    case ipv6
    case dualStack

    public var badgeText: String {
        switch self {
        case .ipv4: return "IPv4"
        case .ipv6: return "IPv6"
        case .dualStack: return "IPv4/6"
        }
    }
}

public enum PortFilterTab: String, CaseIterable, Sendable, Identifiable {
    case all
    case devCommon
    case publicBind
    case closable

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .devCommon: return "常用端口"
        case .publicBind: return "对外监听"
        case .closable: return "可释放"
        }
    }
}

public struct RawListeningSocket: Sendable, Equatable, Hashable {
    public let pid: Int32
    public let port: UInt16
    public let bindAddress: String
    public let isIPv6: Bool

    public init(pid: Int32, port: UInt16, bindAddress: String, isIPv6: Bool) {
        self.pid = pid
        self.port = port
        self.bindAddress = bindAddress
        self.isIPv6 = isIPv6
    }
}

public struct ListeningPortEntry: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let port: UInt16
    public let bindAddress: String
    public let isLoopbackOnly: Bool
    public let family: PortAddressFamily
    public let pid: Int32
    public let processName: String
    public let executablePath: String
    public let appBundlePath: String?
    public let isProtected: Bool
    public let knownServiceHint: String?

    public init(
        id: String? = nil,
        port: UInt16,
        bindAddress: String,
        isLoopbackOnly: Bool,
        family: PortAddressFamily,
        pid: Int32,
        processName: String,
        executablePath: String,
        appBundlePath: String?,
        isProtected: Bool,
        knownServiceHint: String?
    ) {
        self.id = id ?? "\(pid):\(port)"
        self.port = port
        self.bindAddress = bindAddress
        self.isLoopbackOnly = isLoopbackOnly
        self.family = family
        self.pid = pid
        self.processName = processName
        self.executablePath = executablePath
        self.appBundlePath = appBundlePath
        self.isProtected = isProtected
        self.knownServiceHint = knownServiceHint
    }

    public var localBrowserURL: URL? {
        URL(string: "http://localhost:\(port)")
    }

    public var addressDisplay: String {
        isLoopbackOnly ? "仅本机 (\(bindAddress))" : "所有网卡 (\(bindAddress))"
    }

    public var asProcessEntry: ProcessEntry {
        ProcessEntry(
            pid: pid,
            name: processName,
            executablePath: executablePath,
            appBundlePath: appBundlePath,
            footprintBytes: 0,
            cpuPercent: 0,
            isProtected: isProtected
        )
    }
}

public struct PortScanResult: Sendable, Equatable {
    public let entries: [ListeningPortEntry]
    public let durationSeconds: TimeInterval
    public let scannedAt: Date

    public init(entries: [ListeningPortEntry], durationSeconds: TimeInterval, scannedAt: Date = Date()) {
        self.entries = entries
        self.durationSeconds = durationSeconds
        self.scannedAt = scannedAt
    }
}

public enum PortInspector {
    private static let knownHints: [UInt16: String] = [
        80: "HTTP",
        443: "HTTPS",
        3000: "Node / Next.js",
        3001: "Dev Server",
        3306: "MySQL",
        4200: "Angular",
        4321: "Astro",
        5000: "Flask / AirPlay",
        5173: "Vite",
        5432: "PostgreSQL",
        6379: "Redis",
        8000: "Python / Django",
        8080: "HTTP Alt",
        8443: "HTTPS Alt",
        8888: "Jupyter / Proxy",
        9000: "PHP-FPM / Sonar",
        9222: "Chrome DevTools",
        11434: "Ollama",
        27017: "MongoDB"
    ]

    public static func knownServiceHint(for port: UInt16) -> String? {
        knownHints[port]
    }

    public static func normalizeBindAddress(_ raw: String) -> (address: String, isLoopback: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "0.0.0.0" || trimmed == "::" {
            return ("*", false)
        }
        if trimmed == "127.0.0.1" || trimmed == "::1" || trimmed.hasPrefix("127.") {
            return (trimmed, true)
        }
        return (trimmed, false)
    }

    public static func mergeRawListeners(
        _ rawListeners: [RawListeningSocket],
        metadataProvider: (Int32) -> (
            name: String,
            executablePath: String,
            appBundlePath: String?,
            isProtected: Bool
        )?
    ) -> [ListeningPortEntry] {
        struct BucketKey: Hashable {
            let pid: Int32
            let port: UInt16
        }

        var grouped: [BucketKey: [RawListeningSocket]] = [:]
        for item in rawListeners where item.port > 0 && item.pid > 0 {
            grouped[BucketKey(pid: item.pid, port: item.port), default: []].append(item)
        }

        var metadataCache: [Int32: (name: String, executablePath: String, appBundlePath: String?, isProtected: Bool)] = [:]
        var result: [ListeningPortEntry] = []
        result.reserveCapacity(grouped.count)

        for (key, sockets) in grouped {
            let hasV4 = sockets.contains { !$0.isIPv6 }
            let hasV6 = sockets.contains { $0.isIPv6 }
            let family: PortAddressFamily = (hasV4 && hasV6) ? .dualStack : (hasV6 ? .ipv6 : .ipv4)

            let normalized = sockets.map { normalizeBindAddress($0.bindAddress) }
            let hasWildcard = normalized.contains { $0.address == "*" }
            let allLoopback = !hasWildcard && normalized.allSatisfy { $0.isLoopback }

            let chosenAddress: String
            if hasWildcard {
                chosenAddress = "*"
            } else if let ipv4Addr = sockets.first(where: { !$0.isIPv6 }).map({ normalizeBindAddress($0.bindAddress).address }) {
                chosenAddress = ipv4Addr
            } else {
                chosenAddress = normalized.first?.address ?? "*"
            }

            let meta: (name: String, executablePath: String, appBundlePath: String?, isProtected: Bool)
            if let cached = metadataCache[key.pid] {
                meta = cached
            } else if let loaded = metadataProvider(key.pid) {
                metadataCache[key.pid] = loaded
                meta = loaded
            } else {
                let fallback = (name: "PID \(key.pid)", executablePath: "", appBundlePath: String?.none, isProtected: false)
                metadataCache[key.pid] = fallback
                meta = fallback
            }

            result.append(ListeningPortEntry(
                port: key.port,
                bindAddress: chosenAddress,
                isLoopbackOnly: allLoopback,
                family: family,
                pid: key.pid,
                processName: meta.name,
                executablePath: meta.executablePath,
                appBundlePath: meta.appBundlePath,
                isProtected: meta.isProtected,
                knownServiceHint: knownServiceHint(for: key.port)
            ))
        }

        result.sort { lhs, rhs in
            if lhs.port != rhs.port {
                return lhs.port < rhs.port
            }
            if lhs.pid != rhs.pid {
                return lhs.pid < rhs.pid
            }
            return lhs.processName.localizedCaseInsensitiveCompare(rhs.processName) == .orderedAscending
        }

        return result
    }

    public static func filter(
        entries: [ListeningPortEntry],
        filter: PortFilterTab,
        query: String
    ) -> [ListeningPortEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            switch filter {
            case .all:
                break
            case .devCommon:
                if entry.knownServiceHint == nil && !(1024...9999).contains(Int(entry.port)) && entry.port != 11434 && entry.port != 27017 {
                    return false
                }
            case .publicBind:
                if entry.isLoopbackOnly { return false }
            case .closable:
                if entry.isProtected { return false }
            }

            guard !trimmed.isEmpty else { return true }
            if String(entry.port).contains(trimmed) { return true }
            if String(entry.pid).contains(trimmed) { return true }
            if entry.processName.localizedCaseInsensitiveContains(trimmed) { return true }
            if entry.executablePath.localizedCaseInsensitiveContains(trimmed) { return true }
            if let hint = entry.knownServiceHint, hint.localizedCaseInsensitiveContains(trimmed) { return true }
            return false
        }
    }

    public static func scanListeningPorts() -> PortScanResult {
        let start = DispatchTime.now().uptimeNanoseconds
        let rawListeners = readRawListeningSockets()

        let uniquePIDs = Set(rawListeners.map(\.pid))
        var runningAppsByPID: [Int32: (name: String?, bundleID: String?, bundlePath: String?)] = [:]
        if !uniquePIDs.isEmpty {
            for app in NSWorkspace.shared.runningApplications {
                runningAppsByPID[app.processIdentifier] = (
                    app.localizedName,
                    app.bundleIdentifier,
                    app.bundleURL?.path
                )
            }
        }

        let selfPID = getpid()
        let selfUID = getuid()
        var nameBuffer = [CChar](repeating: 0, count: 256)
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 2)

        let entries = mergeRawListeners(rawListeners) { pid in
            let running = runningAppsByPID[pid]
            let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            let execPath = pathLen > 0 ? SystemMonitorSampler.decodeCBuffer(pathBuffer, maxLength: Int(pathLen)) : ""

            let procName: String
            if let appName = running?.name, !appName.isEmpty {
                procName = appName
            } else {
                let len = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
                if len > 0 {
                    procName = SystemMonitorSampler.decodeCBuffer(nameBuffer, maxLength: Int(len))
                } else if !execPath.isEmpty {
                    procName = URL(fileURLWithPath: execPath).lastPathComponent
                } else {
                    procName = "PID \(pid)"
                }
            }

            let bundlePath = SystemMonitorSampler.outermostAppBundlePath(from: execPath) ?? running?.bundlePath
            let uid = SystemMonitorSampler.readProcessUID(pid: pid)
            let isProtected = SystemMonitorSampler.isProtectedProcess(
                pid: pid,
                uid: uid,
                name: procName,
                bundleID: running?.bundleID,
                selfPID: selfPID,
                selfUID: selfUID
            )

            return (
                name: procName,
                executablePath: execPath,
                appBundlePath: bundlePath,
                isProtected: isProtected
            )
        }

        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000.0
        return PortScanResult(entries: entries, durationSeconds: elapsed, scannedAt: Date())
    }

    private static func readRawListeningSockets() -> [RawListeningSocket] {
        let estimatedCount = proc_listallpids(nil, 0)
        let capacity = max(512, Int(estimatedCount) + 128)
        var pids = [Int32](repeating: 0, count: capacity)
        let actualCount = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size))
        guard actualCount > 0 else { return [] }

        let pidCount = min(Int(actualCount), pids.count)
        let fdStride = MemoryLayout<proc_fdinfo>.stride
        let sockInfoSize = Int32(MemoryLayout<socket_fdinfo>.stride)
        let socketFDType = UInt32(PROX_FDTYPE_SOCKET)

        var results: [RawListeningSocket] = []
        var fdBuffer: [proc_fdinfo] = []
        var addrBuffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))

        for i in 0..<pidCount {
            let pid = pids[i]
            guard pid > 0 else { continue }

            let bufferBytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard bufferBytes > 0 else { continue }

            let estimatedFDs = Int(bufferBytes) / fdStride + 16
            if fdBuffer.count < estimatedFDs {
                fdBuffer = [proc_fdinfo](repeating: proc_fdinfo(), count: estimatedFDs)
            }

            let bufferByteCapacity = Int32(fdBuffer.count * fdStride)
            let actualBytes = fdBuffer.withUnsafeMutableBytes { raw in
                proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, bufferByteCapacity)
            }
            guard actualBytes > 0 else { continue }

            let fdCount = min(fdBuffer.count, Int(actualBytes) / fdStride)
            for j in 0..<fdCount {
                let fdInfo = fdBuffer[j]
                guard fdInfo.proc_fdtype == socketFDType else { continue }

                var sockFDInfo = socket_fdinfo()
                let rc = withUnsafeMutableBytes(of: &sockFDInfo) { raw in
                    proc_pidfdinfo(pid, fdInfo.proc_fd, PROC_PIDFDSOCKETINFO, raw.baseAddress, sockInfoSize)
                }
                guard rc == sockInfoSize else { continue }
                guard Int(sockFDInfo.psi.soi_kind) == SOCKINFO_TCP else { continue }

                let tcpInfo = sockFDInfo.psi.soi_proto.pri_tcp
                guard tcpInfo.tcpsi_state == TSI_S_LISTEN else { continue }

                let localPort = UInt16(bigEndian: UInt16(truncatingIfNeeded: tcpInfo.tcpsi_ini.insi_lport))
                guard localPort > 0 else { continue }

                let family = sockFDInfo.psi.soi_family
                if family == AF_INET {
                    var inAddr = tcpInfo.tcpsi_ini.insi_laddr.ina_46.i46a_addr4
                    let addrStr: String
                    if inet_ntop(AF_INET, &inAddr, &addrBuffer, socklen_t(INET6_ADDRSTRLEN)) != nil {
                        addrStr = SystemMonitorSampler.decodeCBuffer(addrBuffer, maxLength: Int(INET6_ADDRSTRLEN))
                    } else {
                        addrStr = "0.0.0.0"
                    }
                    results.append(RawListeningSocket(pid: pid, port: localPort, bindAddress: addrStr, isIPv6: false))
                } else if family == AF_INET6 {
                    var in6Addr = tcpInfo.tcpsi_ini.insi_laddr.ina_6
                    let addrStr: String
                    if inet_ntop(AF_INET6, &in6Addr, &addrBuffer, socklen_t(INET6_ADDRSTRLEN)) != nil {
                        addrStr = SystemMonitorSampler.decodeCBuffer(addrBuffer, maxLength: Int(INET6_ADDRSTRLEN))
                    } else {
                        addrStr = "::"
                    }
                    results.append(RawListeningSocket(pid: pid, port: localPort, bindAddress: addrStr, isIPv6: true))
                }
            }
        }

        return results
    }
}
