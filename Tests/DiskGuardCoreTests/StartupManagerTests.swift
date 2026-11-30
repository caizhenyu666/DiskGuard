import Foundation
import Testing
@testable import DiskGuardCore

private final class MockCommandRunner: CommandExecution, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [(executable: String, argsPrefix: [String], result: CommandExecutionResult)] = []
    private(set) var recordedCommands: [(executable: String, arguments: [String])] = []

    func register(executable: String, argsPrefix: [String], result: CommandExecutionResult) {
        lock.withLock {
            responses.append((executable, argsPrefix, result))
        }
    }

    func run(executable: String, arguments: [String], timeoutSeconds: TimeInterval) -> CommandExecutionResult {
        lock.withLock {
            recordedCommands.append((executable, arguments))
            for entry in responses {
                if entry.executable == executable && arguments.starts(with: entry.argsPrefix) {
                    return entry.result
                }
            }
            return CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
        }
    }
}

@Suite("Startup Items Inspection, Safety Guard & Controller Tests")
struct StartupManagerTests {
    private func makeSandbox() throws -> (
        root: URL,
        home: URL,
        userAgents: URL,
        globalAgents: URL,
        globalDaemons: URL,
        systemAgents: URL,
        systemDaemons: URL,
        appsDir: URL,
        safety: StartupSafetyGuard
    ) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskGuardStartupTests-\(UUID().uuidString)")
        let home = base.appendingPathComponent("home")
        let userAgents = home.appendingPathComponent("Library/LaunchAgents")
        let trash = home.appendingPathComponent(".Trash")
        let globalAgents = base.appendingPathComponent("Library/LaunchAgents")
        let globalDaemons = base.appendingPathComponent("Library/LaunchDaemons")
        let systemAgents = base.appendingPathComponent("System/Library/LaunchAgents")
        let systemDaemons = base.appendingPathComponent("System/Library/LaunchDaemons")
        let appsDir = base.appendingPathComponent("Applications")

        for dir in [userAgents, trash, globalAgents, globalDaemons, systemAgents, systemDaemons, appsDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let safety = StartupSafetyGuard(
            homeDirectory: home,
            globalLaunchAgentsDirectory: globalAgents,
            globalLaunchDaemonsDirectory: globalDaemons,
            systemLaunchAgentsDirectory: systemAgents,
            systemLaunchDaemonsDirectory: systemDaemons
        )
        return (base, home, userAgents, globalAgents, globalDaemons, systemAgents, systemDaemons, appsDir, safety)
    }

    private func cleanup(_ root: URL) {
        try? FileManager.default.removeItem(at: root)
    }

    private func writePlist(_ dict: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: url)
    }

    @Test("StartupSafetyGuard protects system services, com.apple.*, symlinks, traversals, and DiskGuard itself")
    func safetyGuardProtectionAndValidation() throws {
        let sb = try makeSandbox()
        defer { cleanup(sb.root) }

        let validPlist = sb.userAgents.appendingPathComponent("com.example.helper.plist")
        try writePlist(["Label": "com.example.helper", "Program": "/bin/echo"], to: validPlist)
        let validated = try sb.safety.validatePlistMutation(
            plistURL: validPlist,
            kind: .userLaunchAgent,
            label: "com.example.helper",
            isTrashAction: true
        )
        #expect(validated.lastPathComponent == "com.example.helper.plist")

        // System LaunchAgent / LaunchDaemon rejected
        let sysPlist = sb.systemAgents.appendingPathComponent("com.apple.Finder.plist")
        try writePlist(["Label": "com.apple.Finder"], to: sysPlist)
        #expect(throws: StartupGuardRejection.self) {
            try sb.safety.validatePlistMutation(
                plistURL: sysPlist,
                kind: .systemLaunchAgent,
                label: "com.apple.Finder",
                isTrashAction: false
            )
        }

        // com.apple.* inside user LaunchAgents still rejected
        let appleUserPlist = sb.userAgents.appendingPathComponent("com.apple.something.plist")
        try writePlist(["Label": "com.apple.something"], to: appleUserPlist)
        #expect(throws: StartupGuardRejection.self) {
            try sb.safety.validatePlistMutation(
                plistURL: appleUserPlist,
                kind: .userLaunchAgent,
                label: "com.apple.something",
                isTrashAction: true
            )
        }

        // Symlink rejected
        let externalFile = sb.home.appendingPathComponent("outside.plist")
        try writePlist(["Label": "com.example.outside"], to: externalFile)
        let symlinkPlist = sb.userAgents.appendingPathComponent("com.example.link.plist")
        try FileManager.default.createSymbolicLink(at: symlinkPlist, withDestinationURL: externalFile)
        #expect(throws: StartupGuardRejection.symbolicLinkRejected(symlinkPlist.standardizedFileURL.path)) {
            try sb.safety.validatePlistMutation(
                plistURL: symlinkPlist,
                kind: .userLaunchAgent,
                label: "com.example.link",
                isTrashAction: true
            )
        }

        // Path traversal outside allowed root rejected
        let traversal = sb.userAgents.appendingPathComponent("../outside.plist")
        #expect(throws: StartupGuardRejection.self) {
            try sb.safety.validatePlistMutation(
                plistURL: traversal,
                kind: .userLaunchAgent,
                label: "com.example.outside",
                isTrashAction: true
            )
        }

        // Non-.plist file rejected
        let txtFile = sb.userAgents.appendingPathComponent("com.example.txt")
        try Data("hello".utf8).write(to: txtFile)
        #expect(throws: StartupGuardRejection.self) {
            try sb.safety.validatePlistMutation(
                plistURL: txtFile,
                kind: .userLaunchAgent,
                label: "com.example.txt",
                isTrashAction: true
            )
        }

        // Invalid label characters rejected
        for badLabel in ["", "-evil", "bad label", "bad;rm", "bad'quote", "bad\"quote"] {
            #expect(throws: StartupGuardRejection.self) {
                try sb.safety.validateLabel(badLabel)
            }
        }

        // DiskGuard plist protected from trashing
        let selfPlist = sb.userAgents.appendingPathComponent("com.local.diskguard.plist")
        try writePlist(["Label": "com.local.diskguard"], to: selfPlist)
        #expect(throws: StartupGuardRejection.protectedItem("DiskGuard 本应用受保护")) {
            try sb.safety.validatePlistMutation(
                plistURL: selfPlist,
                kind: .userLaunchAgent,
                label: "com.local.diskguard",
                isTrashAction: true
            )
        }
    }

    @Test("StartupLaunchctlParser parses launchctl list, print-disabled, and login items")
    func launchctlAndLoginItemsParsing() {
        let listOutput = """
        PID\tStatus\tLabel
        -\t0\tcom.apple.Safari
        482\t0\tcom.google.keystone.agent
        -\t-15\tcom.example.crashed
        """
        let states = StartupLaunchctlParser.parseLaunchctlList(listOutput)
        #expect(states["com.apple.Safari"] == StartupRuntimeState(isRunning: false, pid: nil, lastExitStatus: 0))
        #expect(states["com.google.keystone.agent"] == StartupRuntimeState(isRunning: true, pid: 482, lastExitStatus: 0))
        #expect(states["com.example.crashed"] == StartupRuntimeState(isRunning: false, pid: nil, lastExitStatus: -15))

        let disabledOutput = """
        disabled services = {
        \t"com.example.agent" => disabled
        \t"com.example.enabled" => enabled
        \t"com.legacy.off" => true
        \t"com.legacy.on" => false
        }
        """
        let disabledMap = StartupLaunchctlParser.parsePrintDisabled(disabledOutput)
        #expect(disabledMap["com.example.agent"] == true)
        #expect(disabledMap["com.example.enabled"] == false)
        #expect(disabledMap["com.legacy.off"] == true)
        #expect(disabledMap["com.legacy.on"] == false)

        let loginOutput = "My App, Pro\t/Applications/My App, Pro.app\tfalse\nHelper\t\ttrue\n"
        let loginEntries = StartupLaunchctlParser.parseLoginItemsOutput(loginOutput)
        #expect(loginEntries.count == 2)
        #expect(loginEntries[0] == LegacyLoginItemEntry(name: "My App, Pro", path: "/Applications/My App, Pro.app", isHidden: false))
        #expect(loginEntries[1] == LegacyLoginItemEntry(name: "Helper", path: nil, isHidden: true))
    }

    @Test("StartupPlistParser detects orphans, triggers, and process matching avoids generic interpreters")
    func plistParsingOrphanAndProcessMatching() throws {
        let sb = try makeSandbox()
        defer { cleanup(sb.root) }

        let existingBin = sb.root.appendingPathComponent("real-agent")
        try Data("#!/bin/sh\n".utf8).write(to: existingBin)

        let activePlistURL = sb.userAgents.appendingPathComponent("com.example.active.plist")
        let activeData = try PropertyListSerialization.data(
            fromPropertyList: [
                "Label": "com.example.active",
                "ProgramArguments": [existingBin.path, "--daemon"],
                "RunAtLoad": true,
                "KeepAlive": ["SuccessfulExit": false],
                "StartInterval": 60
            ],
            format: .xml,
            options: 0
        )

        let parsedActive = try #require(
            StartupPlistParser.parse(data: activeData, fileURL: activePlistURL, homeDirectory: sb.home)
        )
        #expect(parsedActive.label == "com.example.active")
        #expect(parsedActive.isOrphan == false)
        #expect(parsedActive.triggers.runAtLoad == true)
        #expect(parsedActive.triggers.keepAlive == true)
        #expect(parsedActive.triggers.startIntervalSeconds == 60)

        let orphanPlistURL = sb.userAgents.appendingPathComponent("com.example.orphan.plist")
        let orphanData = try PropertyListSerialization.data(
            fromPropertyList: [
                "Label": "com.example.orphan",
                "Program": "/Applications/RemovedApp.app/Contents/MacOS/RemovedApp"
            ],
            format: .xml,
            options: 0
        )
        let parsedOrphan = try #require(
            StartupPlistParser.parse(data: orphanData, fileURL: orphanPlistURL, homeDirectory: sb.home)
        )
        #expect(parsedOrphan.isOrphan == true)

        let processes = [
            ProcessEntry(
                pid: 901,
                name: "real-agent",
                executablePath: existingBin.path,
                appBundlePath: nil,
                footprintBytes: 1024,
                cpuPercent: 0.2,
                isProtected: false
            ),
            ProcessEntry(
                pid: 902,
                name: "sh",
                executablePath: "/bin/sh",
                appBundlePath: nil,
                footprintBytes: 512,
                cpuPercent: 0.0,
                isProtected: false
            )
        ]

        let matchedReal = StartupProcessMatcher.matchRuntime(
            label: "com.example.active",
            executablePath: existingBin.path,
            appBundlePath: nil,
            launchctlStates: [:],
            runningProcesses: processes
        )
        #expect(matchedReal.isRunning == true)
        #expect(matchedReal.pid == 901)

        // Must NOT false-match unrelated /bin/sh running process
        let matchedShell = StartupProcessMatcher.matchRuntime(
            label: "com.example.shellscript",
            executablePath: "/bin/sh",
            appBundlePath: nil,
            launchctlStates: [:],
            runningProcesses: processes
        )
        #expect(matchedShell.isRunning == false)
        #expect(matchedShell.pid == nil)
    }

    @Test("StartupCommandBuilder escapes shell/AppleScript safely and deduplicates trash targets")
    func commandBuilderAndTrashDeduplication() throws {
        let sb = try makeSandbox()
        defer { cleanup(sb.root) }

        let quoted = StartupSafetyGuard.singleQuoteShellArg("/Library/LaunchDaemons/com.foo'bar baz.plist")
        #expect(quoted == "'/Library/LaunchDaemons/com.foo'\\''bar baz.plist'")

        let adminCmd = StartupCommandBuilder.adminToggleDaemonShellCommand(
            label: "com.example.daemon",
            plistPath: "/Library/LaunchDaemons/com.example.daemon.plist",
            enable: false
        )
        let appleScript = StartupCommandBuilder.appleScriptForAdminShellCommand(adminCmd)
        #expect(appleScript.contains("with administrator privileges"))
        #expect(appleScript.contains("launchctl disable 'system/com.example.daemon'"))

        let trashDir = sb.safety.trashDirectory
        let first = StartupSafetyGuard.uniqueTrashDestination(for: "com.test.agent.plist", in: trashDir)
        #expect(first.lastPathComponent == "com.test.agent.plist")
        try Data("x".utf8).write(to: first)

        let second = StartupSafetyGuard.uniqueTrashDestination(for: "com.test.agent.plist", in: trashDir)
        #expect(second.lastPathComponent != "com.test.agent.plist")
        #expect(second.pathExtension == "plist")
    }

    @Test("StartupItemScanner and StartupItemController scan sandbox and mutate user/daemon items safely")
    func endToEndSandboxScanAndControllerMutations() throws {
        let sb = try makeSandbox()
        defer { cleanup(sb.root) }

        let binURL = sb.root.appendingPathComponent("helper-bin")
        try Data("bin".utf8).write(to: binURL)

        let userAgentURL = sb.userAgents.appendingPathComponent("com.example.useragent.plist")
        try writePlist(
            [
                "Label": "com.example.useragent",
                "ProgramArguments": [binURL.path],
                "RunAtLoad": true,
                "Disabled": false
            ],
            to: userAgentURL
        )

        let globalDaemonURL = sb.globalDaemons.appendingPathComponent("com.example.daemon.plist")
        try writePlist(
            [
                "Label": "com.example.daemon",
                "Program": "/Applications/Missing.app/Contents/MacOS/Missing",
                "KeepAlive": true
            ],
            to: globalDaemonURL
        )

        let systemAgentURL = sb.systemAgents.appendingPathComponent("com.apple.core.plist")
        try writePlist(["Label": "com.apple.core", "Program": "/System/Library/CoreServices/Core"], to: systemAgentURL)

        let runner = MockCommandRunner()
        runner.register(
            executable: "/bin/launchctl",
            argsPrefix: ["list"],
            result: CommandExecutionResult(
                exitCode: 0,
                stdout: "PID\tStatus\tLabel\n321\t0\tcom.example.useragent\n-\t0\tcom.apple.core\n",
                stderr: ""
            )
        )
        runner.register(
            executable: "/bin/launchctl",
            argsPrefix: ["print-disabled", "gui/501"],
            result: CommandExecutionResult(
                exitCode: 0,
                stdout: "\"com.example.useragent\" => disabled\n",
                stderr: ""
            )
        )
        runner.register(
            executable: "/bin/launchctl",
            argsPrefix: ["print-disabled", "system"],
            result: CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
        )
        runner.register(
            executable: "/usr/bin/osascript",
            argsPrefix: ["-e", "tell application \"System Events\""],
            result: CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
        )

        let scanner = StartupItemScanner(
            safetyGuard: sb.safety,
            commandRunner: runner,
            applicationsDirectories: [sb.appsDir],
            uid: 501,
            gid: 20
        )

        let scanResult = scanner.scanAll(
            runningProcesses: [],
            selfLaunchAtLoginEnabled: true,
            includeLegacyLoginItems: true
        )

        // Default scan excludes /System/Library/Launch* core services
        #expect(!scanResult.items.contains(where: { $0.label == "com.apple.core" }))

        let userAgent = try #require(scanResult.items.first(where: { $0.label == "com.example.useragent" }))
        #expect(userAgent.isEnabled == false) // launchctl print-disabled overrides plist Disabled=false
        #expect(userAgent.runtime.isRunning == true)
        #expect(userAgent.runtime.pid == 321)
        #expect(userAgent.isProtected == false)
        #expect(userAgent.capability == .directToggleAndTrash)

        let daemon = try #require(scanResult.items.first(where: { $0.label == "com.example.daemon" }))
        #expect(daemon.isOrphan == true)
        #expect(daemon.requiresAdminForToggle == true)
        #expect(daemon.requiresAdminForTrash == true)

        let fullSystemScan = scanner.scanAll(
            runningProcesses: [],
            selfLaunchAtLoginEnabled: true,
            includeLegacyLoginItems: false,
            includeSystemCoreServices: true
        )
        let systemAgent = try #require(fullSystemScan.items.first(where: { $0.label == "com.apple.core" }))
        #expect(systemAgent.isProtected == true)
        #expect(systemAgent.groupCategory == .systemProtected)

        let selfItem = try #require(scanResult.items.first(where: { $0.kind == .appSelfLoginItem }))
        #expect(selfItem.isEnabled == true)

        let controller = StartupItemController(
            safetyGuard: sb.safety,
            commandRunner: runner,
            uid: 501,
            gid: 20
        )

        // Controller must refuse protected system items
        let protectedOutcome = controller.setEnabled(false, item: systemAgent)
        if case .rejected = protectedOutcome {
            // Expected
        } else {
            Issue.record("Expected protected item rejection, got \(protectedOutcome)")
        }

        // Disable user agent invokes launchctl disable + bootout
        let disableOutcome = controller.setEnabled(false, item: userAgent)
        if case .succeeded = disableOutcome {
            // Expected
        } else {
            Issue.record("Expected disable success, got \(disableOutcome)")
        }
        #expect(runner.recordedCommands.contains(where: { $0.executable == "/bin/launchctl" && $0.arguments == ["disable", "gui/501/com.example.useragent"] }))

        // Trash user agent moves plist into sandbox .Trash
        let trashOutcome = controller.moveToTrash(item: userAgent)
        if case .succeeded = trashOutcome {
            // Expected
        } else {
            Issue.record("Expected trash success, got \(trashOutcome)")
        }
        #expect(!FileManager.default.fileExists(atPath: userAgentURL.path))
        #expect(FileManager.default.fileExists(atPath: sb.safety.trashDirectory.appendingPathComponent("com.example.useragent.plist").path))
    }

    @Test("scanEmbeddedAppHelpers filters out dormant login helpers and keeps active ones without runAtLoad badge")
    func embeddedLoginHelperFiltering() throws {
        let sb = try makeSandbox()
        defer { cleanup(sb.root) }

        let dormantHelperDir = sb.appsDir.appendingPathComponent("Dormant.app/Contents/Library/LoginItems/DormantHelper.app/Contents")
        try FileManager.default.createDirectory(at: dormantHelperDir, withIntermediateDirectories: true)
        try writePlist(["CFBundleIdentifier": "com.example.dormant.helper"], to: dormantHelperDir.appendingPathComponent("Info.plist"))

        let activeHelperDir = sb.appsDir.appendingPathComponent("Active.app/Contents/Library/LoginItems/ActiveHelper.app/Contents")
        try FileManager.default.createDirectory(at: activeHelperDir, withIntermediateDirectories: true)
        try writePlist(["CFBundleIdentifier": "com.example.active.helper"], to: activeHelperDir.appendingPathComponent("Info.plist"))

        let runner = MockCommandRunner()
        runner.register(
            executable: "/bin/launchctl",
            argsPrefix: ["list"],
            result: CommandExecutionResult(
                exitCode: 0,
                stdout: "PID\tStatus\tLabel\n444\t0\tcom.example.active.helper\n",
                stderr: ""
            )
        )
        runner.register(
            executable: "/bin/launchctl",
            argsPrefix: ["print-disabled", "gui/501"],
            result: CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
        )
        runner.register(
            executable: "/bin/launchctl",
            argsPrefix: ["print-disabled", "system"],
            result: CommandExecutionResult(exitCode: 0, stdout: "", stderr: "")
        )

        let scanner = StartupItemScanner(
            safetyGuard: sb.safety,
            commandRunner: runner,
            applicationsDirectories: [sb.appsDir],
            uid: 501,
            gid: 20
        )

        let result = scanner.scanAll(
            runningProcesses: [],
            selfLaunchAtLoginEnabled: false,
            includeLegacyLoginItems: false
        )

        #expect(!result.items.contains(where: { $0.label == "com.example.dormant.helper" }))
        let activeItem = try #require(result.items.first(where: { $0.label == "com.example.active.helper" }))
        #expect(activeItem.runtime.isRunning == true)
        #expect(activeItem.runtime.pid == 444)
        #expect(activeItem.triggers.runAtLoad == false)
        #expect(activeItem.capability == .openSystemSettings)
    }
}
