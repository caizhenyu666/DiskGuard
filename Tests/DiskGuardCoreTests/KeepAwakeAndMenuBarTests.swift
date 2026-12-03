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

    @Test("MenuBarLabelFormatter surfaces lid-sleep indicator with and without live metrics")
    func menuBarLidSleepIndicator() {
        let withMetrics = MenuBarLabelFormatter.format(
            showMetrics: true,
            enabledMetrics: [.memory, .cpu],
            memoryRatio: 0.42,
            cpuUsage: 0.15,
            downloadBytesPerSec: 0,
            diskAvailableBytes: 50_000_000_000,
            vpnShortBadge: nil,
            isLidSleepDisabled: true
        )
        #expect(withMetrics == "合盖 · 42% · 15%")

        let withoutMetrics = MenuBarLabelFormatter.format(
            showMetrics: false,
            enabledMetrics: [],
            memoryRatio: 0.42,
            cpuUsage: 0.15,
            downloadBytesPerSec: 0,
            diskAvailableBytes: 50_000_000_000,
            vpnShortBadge: nil,
            isLidSleepDisabled: true
        )
        #expect(withoutMetrics == "合盖")
    }

    @Test("UserPreferences persists lid-sleep and low-battery settings with safe defaults")
    func lidSleepPreferences() {
        let suite = "com.local.diskguard.lidsleep.tests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        let prefs = UserPreferences(suiteName: suite)
        #expect(prefs.keepAwakePreventLidSleep == true)
        #expect(prefs.keepAwakeDefaultDuration == .indefinite)
        #expect(prefs.keepAwakeLowBatteryProtection == true)
        #expect(prefs.lidSleepPasswordlessAuthorized == false)

        prefs.keepAwakePreventLidSleep = false
        prefs.keepAwakeDefaultDuration = .hours2
        prefs.keepAwakeLowBatteryProtection = false
        prefs.lidSleepPasswordlessAuthorized = true

        let reloaded = UserPreferences(suiteName: suite)
        #expect(reloaded.keepAwakePreventLidSleep == false)
        #expect(reloaded.keepAwakeDefaultDuration == .hours2)
        #expect(reloaded.keepAwakeLowBatteryProtection == false)
        #expect(reloaded.lidSleepPasswordlessAuthorized == true)
    }
}

private final class MockCommandRunner: CommandExecution, @unchecked Sendable {
    struct RecordedCall: Equatable, Sendable {
        let executable: String
        let arguments: [String]
    }

    private let lock: OSAllocatedUnfairLock<(calls: [RecordedCall], handler: @Sendable (String, [String]) -> CommandExecutionResult)>

    init(handler: @escaping @Sendable (String, [String]) -> CommandExecutionResult) {
        self.lock = OSAllocatedUnfairLock(initialState: (calls: [], handler: handler))
    }

    func run(executable: String, arguments: [String], timeoutSeconds: TimeInterval) -> CommandExecutionResult {
        let handler = lock.withLock { state -> @Sendable (String, [String]) -> CommandExecutionResult in
            state.calls.append(RecordedCall(executable: executable, arguments: arguments))
            return state.handler
        }
        return handler(executable, arguments)
    }

    var calls: [RecordedCall] {
        lock.withLock { $0.calls }
    }
}

@Suite("LidSleepController & Safety Guard Tests")
struct LidSleepControllerTests {
    @Test("LidSleepCommandBuilder validates usernames and builds visudo-checked sudoers rule")
    func commandBuilderValidationAndRuleGeneration() {
        #expect(LidSleepCommandBuilder.isValidUsername("caizhenyu"))
        #expect(LidSleepCommandBuilder.isValidUsername("alice.smith_01"))
        #expect(!LidSleepCommandBuilder.isValidUsername(""))
        #expect(!LidSleepCommandBuilder.isValidUsername("-baduser"))
        #expect(!LidSleepCommandBuilder.isValidUsername("bad user"))
        #expect(!LidSleepCommandBuilder.isValidUsername("alice;rm -rf /"))
        #expect(!LidSleepCommandBuilder.isValidUsername("alice\nroot"))

        let rule = LidSleepCommandBuilder.sudoersRuleContent(username: "caizhenyu")
        #expect(rule != nil)
        #expect(rule?.contains("caizhenyu ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0") == true)
        #expect(rule?.contains("caizhenyu ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1") == true)

        let installCmd = LidSleepCommandBuilder.installSudoersAndSetSleepCommand(
            username: "caizhenyu",
            disableSleep: true
        )
        #expect(installCmd != nil)
        #expect(installCmd?.contains("/usr/sbin/visudo -cf") == true)
        #expect(installCmd?.contains("/private/etc/sudoers.d/diskguard-pmset") == true)
        #expect(installCmd?.contains("/usr/bin/pmset -a disablesleep 1") == true)
        #expect(LidSleepCommandBuilder.installSudoersAndSetSleepCommand(username: "bad;user", disableSleep: true) == nil)
    }

    @Test("LidSleepCommandBuilder parses pmset -g output across formats")
    func parsePmsetOutput() {
        let disabledOutput = """
        System-wide power settings:
        Currently in use:
         standby              1
         SleepDisabled\t\t1
         sleep                1
        """
        #expect(LidSleepCommandBuilder.parseSleepDisabled(fromPmsetOutput: disabledOutput) == true)

        let enabledOutput = """
        System-wide power settings:
        Currently in use:
         SleepDisabled        0
         sleep                1
        """
        #expect(LidSleepCommandBuilder.parseSleepDisabled(fromPmsetOutput: enabledOutput) == false)

        let absentOutput = """
        System-wide power settings:
        Currently in use:
         sleep                1
        """
        #expect(LidSleepCommandBuilder.parseSleepDisabled(fromPmsetOutput: absentOutput) == false)
    }

    @Test("LidSleepController uses zero-prompt sudo -n when already authorized")
    func passwordlessFastPath() {
        let runner = MockCommandRunner { executable, arguments in
            if executable == LidSleepCommandBuilder.sudoPath {
                return CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
            }
            return CommandExecutionResult(exitCode: 1, stdout: "", stderr: "unexpected")
        }

        let controller = LidSleepController(commandRunner: runner, username: "caizhenyu")
        let enableResult = controller.setLidSleepDisabled(true, allowInteractiveAuth: true)
        #expect(enableResult.succeeded)
        #expect(!enableResult.usedAdminPrompt)
        #expect(enableResult.status.isSleepDisabled)
        #expect(enableResult.status.isPasswordlessAuthorized)
        #expect(enableResult.status.managedByDiskGuard)

        let disableResult = controller.setLidSleepDisabled(false, allowInteractiveAuth: true)
        #expect(disableResult.succeeded)
        #expect(!disableResult.usedAdminPrompt)
        #expect(!disableResult.status.isSleepDisabled)
        #expect(disableResult.status.isPasswordlessAuthorized)
        #expect(!disableResult.status.managedByDiskGuard)

        #expect(runner.calls.count == 2)
        #expect(runner.calls[0].arguments == ["-n", "/usr/bin/pmset", "-a", "disablesleep", "1"])
        #expect(runner.calls[1].arguments == ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
    }

    @Test("LidSleepController prompts once via osascript to install sudoers rule when unauthorized")
    func interactiveFirstTimeSetupAndCancellation() {
        let successRunner = MockCommandRunner { executable, _ in
            if executable == LidSleepCommandBuilder.sudoPath {
                return CommandExecutionResult(exitCode: 1, stdout: "", stderr: "sudo: a password is required")
            }
            if executable == LidSleepCommandBuilder.osascriptPath {
                return CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
            }
            return CommandExecutionResult(exitCode: 0, stdout: " SleepDisabled 0\n", stderr: "")
        }

        let controller = LidSleepController(commandRunner: successRunner, username: "caizhenyu")
        let result = controller.setLidSleepDisabled(true, allowInteractiveAuth: true)
        #expect(result.succeeded)
        #expect(result.usedAdminPrompt)
        #expect(result.status.isSleepDisabled)
        #expect(result.status.isPasswordlessAuthorized)
        #expect(result.status.managedByDiskGuard)

        // Cancelled admin prompt leaves state untouched
        let cancelRunner = MockCommandRunner { executable, _ in
            if executable == LidSleepCommandBuilder.sudoPath {
                return CommandExecutionResult(exitCode: 1, stdout: "", stderr: "sudo: a password is required")
            }
            if executable == LidSleepCommandBuilder.osascriptPath {
                return CommandExecutionResult(exitCode: 1, stdout: "", stderr: "execution error: User canceled. (-128)")
            }
            return CommandExecutionResult(exitCode: 0, stdout: " SleepDisabled 0\n", stderr: "")
        }

        let cancelController = LidSleepController(commandRunner: cancelRunner, username: "caizhenyu")
        let cancelResult = cancelController.setLidSleepDisabled(true, allowInteractiveAuth: true)
        #expect(!cancelResult.succeeded)
        #expect(cancelResult.userCancelled)
        #expect(cancelResult.usedAdminPrompt)
        #expect(!cancelResult.status.isSleepDisabled)
        #expect(!cancelResult.status.isPasswordlessAuthorized)
    }

    @Test("LidSleepController never invokes osascript in non-interactive mode and supports revocation")
    func nonInteractiveAndRevocation() {
        let runner = MockCommandRunner { executable, _ in
            if executable == LidSleepCommandBuilder.sudoPath {
                return CommandExecutionResult(exitCode: 1, stdout: "", stderr: "sudo: a password is required")
            }
            if executable == LidSleepCommandBuilder.pmsetPath {
                return CommandExecutionResult(exitCode: 0, stdout: " SleepDisabled 1\n", stderr: "")
            }
            return CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
        }

        let controller = LidSleepController(commandRunner: runner, username: "caizhenyu")
        let silentResult = controller.setLidSleepDisabled(false, allowInteractiveAuth: false, previouslyManagedByDiskGuard: true)
        #expect(!silentResult.succeeded)
        #expect(!silentResult.usedAdminPrompt)
        #expect(silentResult.status.isSleepDisabled)
        #expect(!silentResult.status.isPasswordlessAuthorized)
        #expect(runner.calls.allSatisfy { $0.executable != LidSleepCommandBuilder.osascriptPath })

        let revokeResult = controller.revokePasswordlessAuthorization(restoreNormalSleep: true)
        #expect(revokeResult.succeeded)
        #expect(revokeResult.usedAdminPrompt)
        #expect(!revokeResult.status.isSleepDisabled)
        #expect(!revokeResult.status.isPasswordlessAuthorized)
    }

    @Test("KeepAwakeSafetyEvaluator enforces low-battery protection only when unplugged and armed")
    func lowBatterySafetyEvaluation() {
        let lowUnplugged = BatteryStats(currentPercent: 14, isCharging: false, isPluggedIn: false, cycleCount: 100, healthPercent: 95)
        let lowPlugged = BatteryStats(currentPercent: 10, isCharging: true, isPluggedIn: true, cycleCount: 100, healthPercent: 95)
        let healthyUnplugged = BatteryStats(currentPercent: 45, isCharging: false, isPluggedIn: false, cycleCount: 100, healthPercent: 95)

        #expect(KeepAwakeSafetyEvaluator.shouldArmLowBatteryGuard(battery: healthyUnplugged) == true)
        #expect(KeepAwakeSafetyEvaluator.shouldArmLowBatteryGuard(battery: lowPlugged) == true)
        #expect(KeepAwakeSafetyEvaluator.shouldArmLowBatteryGuard(battery: lowUnplugged) == false)

        // Triggers when active, armed, unplugged, <= 15%
        #expect(KeepAwakeSafetyEvaluator.shouldAutoRestoreForLowBattery(
            isKeepAwakeActive: true,
            isLidSleepDisabled: true,
            lidManagedByDiskGuard: true,
            protectionEnabled: true,
            lowBatteryGuardArmed: true,
            battery: lowUnplugged
        ) == true)

        // Does NOT trigger when plugged in
        #expect(KeepAwakeSafetyEvaluator.shouldAutoRestoreForLowBattery(
            isKeepAwakeActive: true,
            isLidSleepDisabled: true,
            lidManagedByDiskGuard: true,
            protectionEnabled: true,
            lowBatteryGuardArmed: true,
            battery: lowPlugged
        ) == false)

        // Does NOT trigger when not armed (e.g., user explicitly enabled while already below 15%)
        #expect(KeepAwakeSafetyEvaluator.shouldAutoRestoreForLowBattery(
            isKeepAwakeActive: true,
            isLidSleepDisabled: true,
            lidManagedByDiskGuard: true,
            protectionEnabled: true,
            lowBatteryGuardArmed: false,
            battery: lowUnplugged
        ) == false)

        // Does NOT trigger on desktop Macs without battery
        #expect(KeepAwakeSafetyEvaluator.shouldAutoRestoreForLowBattery(
            isKeepAwakeActive: true,
            isLidSleepDisabled: true,
            lidManagedByDiskGuard: true,
            protectionEnabled: true,
            lowBatteryGuardArmed: true,
            battery: nil
        ) == false)
    }
}
