import Foundation
import IOKit.pwr_mgt
import os
import Testing
@testable import DiskGuardCore

private final class MockPowerBackend: PowerAssertionBackend, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: (nextID: IOPMAssertionID(100), created: [(id: IOPMAssertionID, type: String)](), released: [IOPMAssertionID]()))

    func createAssertion(type: String, name: String) -> IOPMAssertionID? {
        lock.withLock { state in
            state.nextID += 1
            let id = state.nextID
            state.created.append((id, type))
            return id
        }
    }

    func releaseAssertion(id: IOPMAssertionID) {
        lock.withLock { state in
            state.released.append(id)
        }
    }

    var createdAssertions: [(id: IOPMAssertionID, type: String)] {
        lock.withLock { $0.created }
    }

    var releasedIDs: [IOPMAssertionID] {
        lock.withLock { $0.released }
    }
}

@Suite("KeepAwake & MenuBar Metrics Tests")
struct KeepAwakeAndMenuBarTests {
    @Test("KeepAwakeController manages assertion lifecycle, mode switching, and timed expiration")
    func keepAwakeLifecycle() {
        let backend = MockPowerBackend()
        let start = Date(timeIntervalSince1970: 1_700_000_000)

        do {
            let controller = KeepAwakeController(backend: backend, initialMode: .systemAndDisplay)
            let s1 = controller.activate(duration: .minutes30, mode: .systemAndDisplay, now: start)
            #expect(s1.isActive)
            #expect(s1.expiresAt == start.addingTimeInterval(1800))
            #expect(backend.createdAssertions.count == 1)

            // Switching mode releases previous assertion before creating new one
            let s2 = controller.activate(duration: .hour1, mode: .systemOnly, now: start)
            #expect(s2.isActive)
            #expect(s2.mode == .systemOnly)
            #expect(backend.createdAssertions.count == 2)
            #expect(backend.releasedIDs == [101])

            // Before expiration stays active
            let beforeExpiry = controller.refreshIfExpired(now: start.addingTimeInterval(3599))
            #expect(beforeExpiry.isActive)
            #expect(backend.releasedIDs == [101])

            // At or after expiration releases automatically
            let afterExpiry = controller.refreshIfExpired(now: start.addingTimeInterval(3600))
            #expect(!afterExpiry.isActive)
            #expect(backend.releasedIDs == [101, 102])

            // Re-activate indefinite then rely on deinit cleanup
            let s3 = controller.activate(duration: .indefinite, mode: .systemAndDisplay, now: start)
            #expect(s3.isActive)
            #expect(s3.expiresAt == nil)
        }

        #expect(backend.releasedIDs == [101, 102, 103])
    }

    @Test("MenuBarLabelFormatter formats selected metrics in fixed order and respects empty/off states")
    func menuBarFormatting() {
        #expect(MenuBarLabelFormatter.format(
            showMetrics: false,
            enabledMetrics: [.memory, .cpu],
            memoryRatio: 0.62,
            cpuUsage: 0.18,
            downloadBytesPerSec: 2_097_152,
            diskAvailableBytes: 48_000_000_000,
            vpnShortBadge: "VPN"
        ) == nil)

        #expect(MenuBarLabelFormatter.format(
            showMetrics: true,
            enabledMetrics: [],
            memoryRatio: 0.62,
            cpuUsage: 0.18,
            downloadBytesPerSec: 2_097_152,
            diskAvailableBytes: 48_000_000_000,
            vpnShortBadge: "VPN"
        ) == nil)

        let defaultText = MenuBarLabelFormatter.format(
            showMetrics: true,
            enabledMetrics: Set(MenuBarMetric.defaultSelection),
            memoryRatio: 0.62,
            cpuUsage: 0.18,
            downloadBytesPerSec: 2_097_152,
            diskAvailableBytes: 48_000_000_000,
            vpnShortBadge: "TUN"
        )
        #expect(defaultText == "62% · 18% · TUN")

        let fullText = MenuBarLabelFormatter.format(
            showMetrics: true,
            enabledMetrics: Set(MenuBarMetric.allCases),
            memoryRatio: 0.5,
            cpuUsage: 0.25,
            downloadBytesPerSec: 2_097_152,
            diskAvailableBytes: 48_000_000_000,
            vpnShortBadge: nil
        )
        #expect(fullText == "50% · 25% · ↓2.0M/s · 48G")
    }

    @Test("UserPreferences persists menuBarMetrics and keepAwakeMode with backward-compatible defaults")
    func menuBarAndKeepAwakePreferences() {
        let suite = "com.local.diskguard.menubar.tests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        let prefs = UserPreferences(suiteName: suite)
        #expect(prefs.menuBarMetrics == Set(MenuBarMetric.defaultSelection))
        #expect(prefs.keepAwakeMode == .systemAndDisplay)

        prefs.menuBarMetrics = [.disk, .network]
        prefs.keepAwakeMode = .systemOnly

        let reloaded = UserPreferences(suiteName: suite)
        #expect(reloaded.menuBarMetrics == [.disk, .network])
        #expect(reloaded.keepAwakeMode == .systemOnly)
    }
}
