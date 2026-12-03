import Foundation
import IOKit.pwr_mgt
import os

public enum MenuBarMetric: String, CaseIterable, Sendable, Identifiable, Codable, Hashable {
    case memory
    case cpu
    case network
    case disk
    case vpn

    public static let defaultSelection: [MenuBarMetric] = [.memory, .cpu, .vpn]

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .memory: return "内存"
        case .cpu: return "CPU"
        case .network: return "网速"
        case .disk: return "磁盘"
        case .vpn: return "VPN"
        }
    }
}

public enum MenuBarLabelFormatter {
    public static func format(
        showMetrics: Bool,
        enabledMetrics: Set<MenuBarMetric>,
        memoryRatio: Double,
        cpuUsage: Double,
        downloadBytesPerSec: Double,
        diskAvailableBytes: Int64,
        vpnShortBadge: String?,
        isLidSleepDisabled: Bool = false
    ) -> String? {
        var parts: [String] = []
        parts.reserveCapacity(enabledMetrics.count + (isLidSleepDisabled ? 1 : 0))

        if isLidSleepDisabled {
            parts.append("合盖")
        }

        if showMetrics, !enabledMetrics.isEmpty {
            for metric in MenuBarMetric.allCases where enabledMetrics.contains(metric) {
                switch metric {
                case .memory:
                    let pct = Int((max(0, min(1, memoryRatio)) * 100).rounded())
                    parts.append("\(pct)%")
                case .cpu:
                    let pct = Int((max(0, cpuUsage) * 100).rounded())
                    parts.append("\(pct)%")
                case .network:
                    parts.append("↓\(NetworkSpeedFormatter.compact(bytesPerSec: downloadBytesPerSec))")
                case .disk:
                    parts.append(compactDiskGB(diskAvailableBytes))
                case .vpn:
                    if let vpnShortBadge, !vpnShortBadge.isEmpty {
                        parts.append(vpnShortBadge)
                    }
                }
            }
        }

        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    public static func compactDiskGB(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let tb = Double(clamped) / 1_000_000_000_000.0
        if tb >= 1.0 {
            return String(format: "%.1fT", tb)
        }
        let gb = Double(clamped) / 1_000_000_000.0
        if gb >= 10 {
            return "\(Int(gb.rounded()))G"
        }
        if gb >= 1 {
            return String(format: "%.1fG", gb)
        }
        let mb = Double(clamped) / 1_000_000.0
        return "\(Int(mb.rounded()))M"
    }
}

public enum KeepAwakeMode: String, CaseIterable, Sendable, Identifiable, Codable, Hashable {
    case systemAndDisplay
    case systemOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .systemAndDisplay: return "保持亮屏"
        case .systemOnly: return "允许息屏"
        }
    }

    public var descriptionText: String {
        switch self {
        case .systemAndDisplay: return "阻止系统与屏幕自动休眠"
        case .systemOnly: return "保持后台任务运行，允许屏幕自动熄灭"
        }
    }

    public var assertionType: String {
        switch self {
        case .systemAndDisplay:
            return kIOPMAssertionTypePreventUserIdleDisplaySleep
        case .systemOnly:
            return kIOPMAssertionTypePreventUserIdleSystemSleep
        }
    }
}

public enum KeepAwakeDuration: String, CaseIterable, Sendable, Identifiable, Codable, Hashable {
    case minutes30
    case hour1
    case hours2
    case hours4
    case indefinite

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .minutes30: return "30分"
        case .hour1: return "1小时"
        case .hours2: return "2小时"
        case .hours4: return "4小时"
        case .indefinite: return "持续"
        }
    }

    public var displayName: String {
        switch self {
        case .minutes30: return "30 分钟"
        case .hour1: return "1 小时"
        case .hours2: return "2 小时"
        case .hours4: return "4 小时"
        case .indefinite: return "持续防休眠"
        }
    }

    public var seconds: TimeInterval? {
        switch self {
        case .minutes30: return 1_800
        case .hour1: return 3_600
        case .hours2: return 7_200
        case .hours4: return 14_400
        case .indefinite: return nil
        }
    }
}

public struct KeepAwakeState: Sendable, Equatable {
    public let isActive: Bool
    public let mode: KeepAwakeMode
    public let duration: KeepAwakeDuration
    public let expiresAt: Date?

    public init(
        isActive: Bool = false,
        mode: KeepAwakeMode = .systemAndDisplay,
        duration: KeepAwakeDuration = .hour1,
        expiresAt: Date? = nil
    ) {
        self.isActive = isActive
        self.mode = mode
        self.duration = duration
        self.expiresAt = expiresAt
    }

    public static let inactive = KeepAwakeState()

    public func remainingText(now: Date = Date()) -> String {
        guard isActive else { return "未开启" }
        guard let expiresAt else { return "持续防休眠" }
        let remaining = max(0, expiresAt.timeIntervalSince(now))
        if remaining <= 0 {
            return "即将恢复"
        }
        let totalMinutes = Int(ceil(remaining / 60.0))
        if totalMinutes >= 60 {
            let hours = totalMinutes / 60
            let mins = totalMinutes % 60
            return mins == 0 ? "剩余 \(hours) 小时" : "剩余 \(hours)h \(mins)m"
        }
        return "剩余 \(totalMinutes) 分钟"
    }
}

public protocol PowerAssertionBackend: Sendable {
    func createAssertion(type: String, name: String) -> IOPMAssertionID?
    func releaseAssertion(id: IOPMAssertionID)
}

public struct IOPowerAssertionBackend: PowerAssertionBackend {
    public init() {}

    public func createAssertion(type: String, name: String) -> IOPMAssertionID? {
        var assertionID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name as CFString,
            &assertionID
        )
        guard status == kIOReturnSuccess else {
            return nil
        }
        return assertionID
    }

    public func releaseAssertion(id: IOPMAssertionID) {
        _ = IOPMAssertionRelease(id)
    }
}

public final class KeepAwakeController: Sendable {
    private struct InternalState: Sendable {
        var assertionID: IOPMAssertionID?
        var publicState: KeepAwakeState
    }

    private let backend: any PowerAssertionBackend
    private let lock: OSAllocatedUnfairLock<InternalState>

    public init(
        backend: any PowerAssertionBackend = IOPowerAssertionBackend(),
        initialMode: KeepAwakeMode = .systemAndDisplay
    ) {
        self.backend = backend
        self.lock = OSAllocatedUnfairLock(
            initialState: InternalState(
                assertionID: nil,
                publicState: KeepAwakeState(isActive: false, mode: initialMode)
            )
        )
    }

    deinit {
        let idToRelease = lock.withLock { state -> IOPMAssertionID? in
            let id = state.assertionID
            state.assertionID = nil
            return id
        }
        if let idToRelease {
            backend.releaseAssertion(id: idToRelease)
        }
    }

    public var currentState: KeepAwakeState {
        lock.withLock { $0.publicState }
    }

    @discardableResult
    public func activate(
        duration: KeepAwakeDuration,
        mode: KeepAwakeMode,
        now: Date = Date()
    ) -> KeepAwakeState {
        let previousID = lock.withLock { state -> IOPMAssertionID? in
            let old = state.assertionID
            state.assertionID = nil
            return old
        }
        if let previousID {
            backend.releaseAssertion(id: previousID)
        }

        let reason = "DiskGuard 防休眠：\(mode.displayName)（\(duration.displayName)）"
        guard let newID = backend.createAssertion(type: mode.assertionType, name: reason) else {
            let failedState = KeepAwakeState(isActive: false, mode: mode, duration: duration, expiresAt: nil)
            lock.withLock { state in
                state.publicState = failedState
            }
            return failedState
        }

        let expiresAt = duration.seconds.map { now.addingTimeInterval($0) }
        let nextState = KeepAwakeState(
            isActive: true,
            mode: mode,
            duration: duration,
            expiresAt: expiresAt
        )
        lock.withLock { state in
            state.assertionID = newID
            state.publicState = nextState
        }
        return nextState
    }

    @discardableResult
    public func deactivate() -> KeepAwakeState {
        let (idToRelease, nextState) = lock.withLock { state -> (IOPMAssertionID?, KeepAwakeState) in
            let id = state.assertionID
            state.assertionID = nil
            let updated = KeepAwakeState(
                isActive: false,
                mode: state.publicState.mode,
                duration: state.publicState.duration,
                expiresAt: nil
            )
            state.publicState = updated
            return (id, updated)
        }
        if let idToRelease {
            backend.releaseAssertion(id: idToRelease)
        }
        return nextState
    }

    @discardableResult
    public func refreshIfExpired(now: Date = Date()) -> KeepAwakeState {
        let shouldExpire = lock.withLock { state -> Bool in
            guard state.publicState.isActive,
                  let expiresAt = state.publicState.expiresAt else {
                return false
            }
            return now >= expiresAt
        }
        if shouldExpire {
            return deactivate()
        }
        return currentState
    }
}
