import Foundation
import Darwin
import Testing
@testable import DiskGuardCore

@Suite("PortInspector Tests")
struct PortInspectorTests {
    @Test("normalizeBindAddress identifies wildcard and loopback addresses")
    func normalizeAddresses() {
        #expect(PortInspector.normalizeBindAddress("0.0.0.0") == ("*", false))
        #expect(PortInspector.normalizeBindAddress("::") == ("*", false))
        #expect(PortInspector.normalizeBindAddress("") == ("*", false))
        #expect(PortInspector.normalizeBindAddress("127.0.0.1") == ("127.0.0.1", true))
        #expect(PortInspector.normalizeBindAddress("::1") == ("::1", true))
        #expect(PortInspector.normalizeBindAddress("192.168.1.25") == ("192.168.1.25", false))
    }

    @Test("mergeRawListeners merges IPv4 and IPv6 sockets for the same PID and port")
    func mergeDualStackListeners() {
        let raw = [
            RawListeningSocket(pid: 200, port: 3000, bindAddress: "127.0.0.1", isIPv6: false),
            RawListeningSocket(pid: 200, port: 3000, bindAddress: "::1", isIPv6: true),
            RawListeningSocket(pid: 100, port: 8080, bindAddress: "0.0.0.0", isIPv6: false)
        ]

        let merged = PortInspector.mergeRawListeners(raw) { pid in
            (name: pid == 200 ? "node" : "java", executablePath: "/usr/local/bin/tool", appBundlePath: nil, isProtected: false)
        }

        #expect(merged.count == 2)
        #expect(merged[0].port == 3000)
        #expect(merged[0].family == .dualStack)
        #expect(merged[0].isLoopbackOnly == true)
        #expect(merged[0].bindAddress == "127.0.0.1")
        #expect(merged[0].knownServiceHint == "Node / Next.js")

        #expect(merged[1].port == 8080)
        #expect(merged[1].family == .ipv4)
        #expect(merged[1].isLoopbackOnly == false)
        #expect(merged[1].bindAddress == "*")
    }

    @Test("filter supports devCommon, publicBind, closable, and query matching")
    func filterPorts() {
        let entries = [
            ListeningPortEntry(
                port: 3000, bindAddress: "127.0.0.1", isLoopbackOnly: true, family: .ipv4,
                pid: 111, processName: "node", executablePath: "/opt/homebrew/bin/node",
                appBundlePath: nil, isProtected: false, knownServiceHint: "Node / Next.js"
            ),
            ListeningPortEntry(
                port: 50000, bindAddress: "*", isLoopbackOnly: false, family: .ipv6,
                pid: 222, processName: "ControlCenter", executablePath: "/System/Library/CoreServices/ControlCenter",
                appBundlePath: nil, isProtected: true, knownServiceHint: nil
            )
        ]

        #expect(PortInspector.filter(entries: entries, filter: .all, query: "").count == 2)
        #expect(PortInspector.filter(entries: entries, filter: .devCommon, query: "").map(\.port) == [3000])
        #expect(PortInspector.filter(entries: entries, filter: .publicBind, query: "").map(\.port) == [50000])
        #expect(PortInspector.filter(entries: entries, filter: .closable, query: "").map(\.port) == [3000])
        #expect(PortInspector.filter(entries: entries, filter: .all, query: "next").map(\.port) == [3000])
        #expect(PortInspector.filter(entries: entries, filter: .all, query: "50000").map(\.pid) == [222])
    }

    @Test("Live scanListeningPorts detects a real TCP socket bound by the current process")
    func liveSocketDetection() throws {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        #expect(fd >= 0)
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRC = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        #expect(bindRC == 0)
        #expect(Darwin.listen(fd, 1) == 0)

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRC = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &addrLen)
            }
        }
        #expect(nameRC == 0)
        let boundPort = UInt16(bigEndian: boundAddr.sin_port)
        #expect(boundPort > 0)

        let selfPID = getpid()
        let result = PortInspector.scanListeningPorts()
        let matched = result.entries.first { $0.pid == selfPID && $0.port == boundPort }
        let found = try #require(matched)
        #expect(found.bindAddress == "127.0.0.1")
        #expect(found.isLoopbackOnly == true)
        #expect(found.isProtected == true)
    }
}
