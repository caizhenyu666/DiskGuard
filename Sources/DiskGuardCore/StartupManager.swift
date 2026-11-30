import Foundation
import AppKit
import Darwin
import os

public struct CommandExecutionResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: String, stderr: String, timedOut: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

public protocol CommandExecution: Sendable {
    func run(executable: String, arguments: [String], timeoutSeconds: TimeInterval) -> CommandExecutionResult
}

public struct ProcessCommandRunner: CommandExecution, Sendable {
    public init() {}

    public func run(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval = 5.0
    ) -> CommandExecutionResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let terminationSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            terminationSemaphore.signal()
        }

        let stdoutBox = OSAllocatedUnfairLock(initialState: Data())
        let stderrBox = OSAllocatedUnfairLock(initialState: Data())
        let ioGroup = DispatchGroup()

        do {
            try process.run()
        } catch {
            return CommandExecutionResult(
                exitCode: -1,
                stdout: "",
                stderr: error.localizedDescription,
                timedOut: false
            )
        }

        // Drain stdout and stderr concurrently before waiting on exit to avoid 64KB pipe deadlocks.
        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            stdoutBox.withLock { $0 = data }
            ioGroup.leave()
        }

        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            stderrBox.withLock { $0 = data }
            ioGroup.leave()
        }

        let waitResult = terminationSemaphore.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            process.terminate()
            _ = terminationSemaphore.wait(timeout: .now() + 0.5)
            _ = ioGroup.wait(timeout: .now() + 0.5)
            let outStr = String(data: stdoutBox.withLock { $0 }, encoding: .utf8) ?? ""
            let errStr = String(data: stderrBox.withLock { $0 }, encoding: .utf8) ?? ""
            return CommandExecutionResult(exitCode: -1, stdout: outStr, stderr: errStr, timedOut: true)
        }

        _ = ioGroup.wait(timeout: .now() + 1.0)
        let outStr = String(data: stdoutBox.withLock { $0 }, encoding: .utf8) ?? ""
        let errStr = String(data: stderrBox.withLock { $0 }, encoding: .utf8) ?? ""
        return CommandExecutionResult(
            exitCode: process.terminationStatus,
            stdout: outStr,
            stderr: errStr,
            timedOut: false
        )
    }
}

public struct LegacyLoginItemEntry: Sendable, Equatable {
    public let name: String
    public let path: String?
    public let isHidden: Bool

    public init(name: String, path: String?, isHidden: Bool) {
        self.name = name
        self.path = path
        self.isHidden = isHidden
    }
}

public enum StartupLaunchctlParser {
    public static func parseLaunchctlList(_ output: String) -> [String: StartupRuntimeState] {
        var result: [String: StartupRuntimeState] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("PID\t") || line.hasPrefix("PID ") { continue }

            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            let pidStr: String
            let statusStr: String
            let label: String

            if parts.count == 3 {
                pidStr = String(parts[0]).trimmingCharacters(in: .whitespaces)
                statusStr = String(parts[1]).trimmingCharacters(in: .whitespaces)
                label = String(parts[2]).trimmingCharacters(in: .whitespaces)
            } else {
                let spaceParts = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
                guard spaceParts.count == 3 else { continue }
                pidStr = String(spaceParts[0])
                statusStr = String(spaceParts[1])
                label = String(spaceParts[2])
            }

            guard !label.isEmpty else { continue }
            let pid: Int32? = (pidStr == "-") ? nil : Int32(pidStr)
            let exitStatus: Int32? = (statusStr == "-") ? nil : Int32(statusStr)
            result[label] = StartupRuntimeState(
                isRunning: pid != nil,
                pid: pid,
                lastExitStatus: exitStatus
            )
        }
        return result
    }

    public static func parsePrintDisabled(_ output: String) -> [String: Bool] {
        var disabledMap: [String: Bool] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let arrowRange = line.range(of: "=>") else { continue }

            let lhsRaw = String(line[..<arrowRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rhsRaw = String(line[arrowRange.upperBound...])
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ";,")))
                .lowercased()

            let label: String
            if lhsRaw.hasPrefix("\"") && lhsRaw.hasSuffix("\"") && lhsRaw.count >= 2 {
                label = String(lhsRaw.dropFirst().dropLast())
            } else {
                label = lhsRaw
            }
            guard !label.isEmpty else { continue }

            if rhsRaw == "disabled" || rhsRaw == "true" {
                disabledMap[label] = true
            } else if rhsRaw == "enabled" || rhsRaw == "false" {
                disabledMap[label] = false
            }
        }
        return disabledMap
    }

    public static func parseLoginItemsOutput(_ output: String) -> [LegacyLoginItemEntry] {
        var entries: [LegacyLoginItemEntry] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard !parts.isEmpty else { continue }
            let name = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let rawPath = parts.count >= 2 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let cleanPath: String? = (rawPath.isEmpty || rawPath == "missing value") ? nil : rawPath

            let hiddenRaw = parts.count >= 3 ? String(parts[2]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() : "false"
            let isHidden = (hiddenRaw == "true" || hiddenRaw == "1")

            entries.append(LegacyLoginItemEntry(name: name, path: cleanPath, isHidden: isHidden))
        }
        return entries
    }
}

public struct ParsedLaunchPlist: Sendable, Equatable {
    public let label: String
    public let executablePath: String?
    public let programArguments: [String]
    public let triggers: StartupTriggerSummary
    public let plistDisabled: Bool?
    public let associatedBundleIdentifiers: [String]
    public let isOrphan: Bool

    public init(
        label: String,
        executablePath: String?,
        programArguments: [String],
        triggers: StartupTriggerSummary,
        plistDisabled: Bool?,
        associatedBundleIdentifiers: [String],
        isOrphan: Bool
    ) {
        self.label = label
        self.executablePath = executablePath
        self.programArguments = programArguments
        self.triggers = triggers
        self.plistDisabled = plistDisabled
        self.associatedBundleIdentifiers = associatedBundleIdentifiers
        self.isOrphan = isOrphan
    }
}

public enum StartupPlistParser {
    public static func parse(
        data: Data,
        fileURL: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> ParsedLaunchPlist? {
        guard let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plistObj as? [String: Any] else {
            return nil
        }

        let fallbackLabel = fileURL.deletingPathExtension().lastPathComponent
        let label = (dict["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel = (label?.isEmpty == false) ? label! : fallbackLabel

        let program = (dict["Program"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let args = (dict["ProgramArguments"] as? [String]) ?? []

        let rawExec = (program?.isEmpty == false ? program : nil)
            ?? args.first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        let expandedExec = rawExec.map { expandTilde($0, homeDirectory: homeDirectory) }
        let normalizedArgs = args.enumerated().map { idx, arg in
            idx == 0 ? expandTilde(arg, homeDirectory: homeDirectory) : arg
        }

        let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
        let keepAlive: Bool = {
            if let boolVal = dict["KeepAlive"] as? Bool {
                return boolVal
            }
            if let dictVal = dict["KeepAlive"] as? [String: Any] {
                return !dictVal.isEmpty
            }
            return false
        }()
        let startInterval = dict["StartInterval"] as? Int
        let hasCalendar = dict["StartCalendarInterval"] != nil
        let plistDisabled = dict["Disabled"] as? Bool

        var bundleIDs: [String] = []
        if let single = dict["AssociatedBundleIdentifiers"] as? String, !single.isEmpty {
            bundleIDs.append(single)
        } else if let many = dict["AssociatedBundleIdentifiers"] as? [String] {
            bundleIDs.append(contentsOf: many.filter { !$0.isEmpty })
        }

        let isOrphan: Bool = {
            guard let exec = expandedExec, exec.hasPrefix("/") else { return false }
            return !fileExists(exec)
        }()

        return ParsedLaunchPlist(
            label: resolvedLabel,
            executablePath: expandedExec,
            programArguments: normalizedArgs,
            triggers: StartupTriggerSummary(
                runAtLoad: runAtLoad,
                keepAlive: keepAlive,
                startIntervalSeconds: startInterval,
                hasCalendarSchedule: hasCalendar
            ),
            plistDisabled: plistDisabled,
            associatedBundleIdentifiers: bundleIDs,
            isOrphan: isOrphan
        )
    }

    public static func expandTilde(_ path: String, homeDirectory: URL) -> String {
        if path == "~" {
            return homeDirectory.standardizedFileURL.path
        }
        if path.hasPrefix("~/") {
            let suffix = String(path.dropFirst(2))
            return homeDirectory.appendingPathComponent(suffix).standardizedFileURL.path
        }
        return path
    }
}

public enum StartupProcessMatcher {
    public static let genericInterpreters: Set<String> = [
        "/bin/sh",
        "/bin/bash",
        "/bin/zsh",
        "/usr/bin/env",
        "/usr/bin/python",
        "/usr/bin/python3",
        "/usr/bin/osascript",
        "/usr/bin/open",
        "/usr/bin/perl",
        "/usr/bin/ruby",
        "/usr/bin/nohup"
    ]

    public static func matchRuntime(
        label: String,
        executablePath: String?,
        appBundlePath: String?,
        isEmbeddedHelper: Bool = false,
        launchctlStates: [String: StartupRuntimeState],
        runningProcesses: [ProcessEntry]
    ) -> StartupRuntimeState {
        let launchState = launchctlStates[label]
        if let launchState, launchState.isRunning {
            return launchState
        }

        if let execPath = executablePath,
           execPath.hasPrefix("/"),
           !genericInterpreters.contains(execPath) {
            if let proc = runningProcesses.first(where: { $0.executablePath == execPath }) {
                return StartupRuntimeState(
                    isRunning: true,
                    pid: proc.pid,
                    lastExitStatus: launchState?.lastExitStatus
                )
            }
        }

        if isEmbeddedHelper, let helperBundle = appBundlePath, !helperBundle.isEmpty {
            let prefix = helperBundle.hasSuffix("/") ? helperBundle : helperBundle + "/"
            if let proc = runningProcesses.first(where: { $0.executablePath.hasPrefix(prefix) }) {
                return StartupRuntimeState(
                    isRunning: true,
                    pid: proc.pid,
                    lastExitStatus: launchState?.lastExitStatus
                )
            }
        }

        return launchState ?? StartupRuntimeState()
    }
}

public enum StartupCommandBuilder {
    public static func guiDomain(uid: uid_t) -> String {
        "gui/\(uid)"
    }

    public static func userDomainTarget(uid: uid_t, label: String) -> String {
        "gui/\(uid)/\(label)"
    }

    public static func systemDomainTarget(label: String) -> String {
        "system/\(label)"
    }

    public static func adminToggleDaemonShellCommand(
        label: String,
        plistPath: String,
        enable: Bool
    ) -> String {
        let target = StartupSafetyGuard.singleQuoteShellArg(systemDomainTarget(label: label))
        let quotedPlist = StartupSafetyGuard.singleQuoteShellArg(plistPath)
        if enable {
            return "/usr/libexec/PlistBuddy -c 'Delete :Disabled' \(quotedPlist) >/dev/null 2>&1 || true; "
                + "/bin/launchctl enable \(target) && "
                + "(/bin/launchctl bootstrap system \(quotedPlist) >/dev/null 2>&1 || /bin/launchctl kickstart -k \(target) >/dev/null 2>&1 || true)"
        } else {
            return "/bin/launchctl disable \(target) && "
                + "(/bin/launchctl bootout \(target) >/dev/null 2>&1 || /bin/launchctl bootout system \(quotedPlist) >/dev/null 2>&1 || true)"
        }
    }

    public static func adminTrashPlistShellCommand(
        kind: StartupItemKind,
        uid: uid_t,
        gid: gid_t,
        label: String,
        plistPath: String,
        trashDestinationPath: String
    ) -> String {
        let quotedPlist = StartupSafetyGuard.singleQuoteShellArg(plistPath)
        let quotedDest = StartupSafetyGuard.singleQuoteShellArg(trashDestinationPath)
        let stopCommand: String

        switch kind {
        case .globalLaunchDaemon:
            let target = StartupSafetyGuard.singleQuoteShellArg(systemDomainTarget(label: label))
            stopCommand = "/bin/launchctl bootout \(target) >/dev/null 2>&1 || /bin/launchctl bootout system \(quotedPlist) >/dev/null 2>&1 || true; "
                + "/bin/launchctl disable \(target) >/dev/null 2>&1 || true; "
        case .globalLaunchAgent:
            let domain = StartupSafetyGuard.singleQuoteShellArg(guiDomain(uid: uid))
            let target = StartupSafetyGuard.singleQuoteShellArg(userDomainTarget(uid: uid, label: label))
            stopCommand = "/bin/launchctl bootout \(target) >/dev/null 2>&1 || /bin/launchctl bootout \(domain) \(quotedPlist) >/dev/null 2>&1 || true; "
                + "/bin/launchctl disable \(target) >/dev/null 2>&1 || true; "
        default:
            stopCommand = ""
        }

        return stopCommand
            + "/bin/mv -n \(quotedPlist) \(quotedDest) && /usr/sbin/chown \(uid):\(gid) \(quotedDest)"
    }

    public static func appleScriptForAdminShellCommand(_ shellCommand: String) -> String {
        let escaped = StartupSafetyGuard.escapeAppleScriptString(shellCommand)
        return "do shell script \"\(escaped)\" with administrator privileges"
    }
}

public final class StartupItemScanner: Sendable {
    public let safetyGuard: StartupSafetyGuard
    public let commandRunner: any CommandExecution
    public let applicationsDirectories: [URL]
    public let uid: uid_t
    public let gid: gid_t

    public init(
        safetyGuard: StartupSafetyGuard = StartupSafetyGuard(),
        commandRunner: any CommandExecution = ProcessCommandRunner(),
        applicationsDirectories: [URL]? = nil,
        uid: uid_t = getuid(),
        gid: gid_t = getgid()
    ) {
        self.safetyGuard = safetyGuard
        self.commandRunner = commandRunner
        self.applicationsDirectories = applicationsDirectories ?? [
            URL(fileURLWithPath: "/Applications"),
            safetyGuard.homeDirectory.appendingPathComponent("Applications")
        ]
        self.uid = uid
        self.gid = gid
    }

    public func scanAll(
        runningProcesses: [ProcessEntry] = [],
        selfLaunchAtLoginEnabled: Bool = false,
        includeLegacyLoginItems: Bool = true,
        includeSystemCoreServices: Bool = false
    ) -> StartupScanResult {
        let start = CFAbsoluteTimeGetCurrent()

        let listRes = commandRunner.run(executable: "/bin/launchctl", arguments: ["list"], timeoutSeconds: 4.0)
        let launchctlStates = listRes.exitCode == 0
            ? StartupLaunchctlParser.parseLaunchctlList(listRes.stdout)
            : [:]

        let userDisabledRes = commandRunner.run(
            executable: "/bin/launchctl",
            arguments: ["print-disabled", StartupCommandBuilder.guiDomain(uid: uid)],
            timeoutSeconds: 4.0
        )
        let userDisabledMap = userDisabledRes.exitCode == 0
            ? StartupLaunchctlParser.parsePrintDisabled(userDisabledRes.stdout)
            : [:]

        let systemDisabledRes = commandRunner.run(
            executable: "/bin/launchctl",
            arguments: ["print-disabled", "system"],
            timeoutSeconds: 4.0
        )
        let systemDisabledMap = systemDisabledRes.exitCode == 0
            ? StartupLaunchctlParser.parsePrintDisabled(systemDisabledRes.stdout)
            : [:]

        var items: [StartupItem] = []
        var seenLaunchLabels = Set<String>()

        var directories: [(kind: StartupItemKind, url: URL, disabledMap: [String: Bool])] = [
            (.userLaunchAgent, safetyGuard.userLaunchAgentsDirectory, userDisabledMap),
            (.globalLaunchAgent, safetyGuard.globalLaunchAgentsDirectory, userDisabledMap),
            (.globalLaunchDaemon, safetyGuard.globalLaunchDaemonsDirectory, systemDisabledMap)
        ]
        if includeSystemCoreServices {
            directories.append((.systemLaunchAgent, safetyGuard.systemLaunchAgentsDirectory, userDisabledMap))
            directories.append((.systemLaunchDaemon, safetyGuard.systemLaunchDaemonsDirectory, systemDisabledMap))
        }

        for entry in directories {
            let scanned = scanLaunchDirectory(
                kind: entry.kind,
                directory: entry.url,
                disabledMap: entry.disabledMap,
                launchctlStates: launchctlStates,
                runningProcesses: runningProcesses
            )
            for item in scanned {
                seenLaunchLabels.insert(item.label.lowercased())
                items.append(item)
            }
        }

        // DiskGuard self login item
        let selfBundlePath = Bundle.main.bundlePath.hasSuffix(".app") ? Bundle.main.bundlePath : nil
        let selfExecPath = Bundle.main.executablePath
        items.append(
            StartupItem(
                id: "appSelfLoginItem::com.local.diskguard",
                displayName: "DiskGuard（本应用）",
                label: "com.local.diskguard",
                kind: .appSelfLoginItem,
                groupCategory: .loginItems,
                plistURL: nil,
                executablePath: selfExecPath,
                programArguments: [],
                appBundlePath: selfBundlePath,
                isEnabled: selfLaunchAtLoginEnabled,
                runtime: StartupRuntimeState(isRunning: true, pid: getpid(), lastExitStatus: nil),
                triggers: StartupTriggerSummary(runAtLoad: true),
                isOrphan: false,
                capability: .selfLoginToggle,
                protectionReason: nil
            )
        )

        var loginItemsAccess: LoginItemsAccessStatus = .available
        if includeLegacyLoginItems {
            let (loginItems, access) = scanLegacyLoginItems(runningProcesses: runningProcesses)
            loginItemsAccess = access
            items.append(contentsOf: loginItems)
        }

        let embedded = scanEmbeddedAppHelpers(
            seenLaunchLabels: seenLaunchLabels,
            userDisabledMap: userDisabledMap,
            launchctlStates: launchctlStates,
            runningProcesses: runningProcesses
        )
        items.append(contentsOf: embedded)

        let sorted = Self.sortItems(items)
        let duration = max(0, CFAbsoluteTimeGetCurrent() - start)
        return StartupScanResult(
            items: sorted,
            loginItemsAccess: loginItemsAccess,
            durationSeconds: duration
        )
    }

    private func scanLaunchDirectory(
        kind: StartupItemKind,
        directory: URL,
        disabledMap: [String: Bool],
        launchctlStates: [String: StartupRuntimeState],
        runningProcesses: [ProcessEntry]
    ) -> [StartupItem] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var result: [StartupItem] = []
        for fileURL in entries where fileURL.pathExtension.lowercased() == "plist" {
            guard let data = try? Data(contentsOf: fileURL),
                  let parsed = StartupPlistParser.parse(
                    data: data,
                    fileURL: fileURL,
                    homeDirectory: safetyGuard.homeDirectory
                  ) else {
                continue
            }

            let appBundlePath = resolveAppBundlePath(
                executablePath: parsed.executablePath,
                associatedBundleIdentifiers: parsed.associatedBundleIdentifiers
            )
            let protectionReason = safetyGuard.protectionReason(
                kind: kind,
                label: parsed.label,
                plistURL: fileURL,
                executablePath: parsed.executablePath
            )

            let runtime = StartupProcessMatcher.matchRuntime(
                label: parsed.label,
                executablePath: parsed.executablePath,
                appBundlePath: appBundlePath,
                launchctlStates: launchctlStates,
                runningProcesses: runningProcesses
            )

            let isDisabled = disabledMap[parsed.label] ?? parsed.plistDisabled ?? false
            let isEnabled = !isDisabled

            let capability: StartupControlCapability
            if let protectionReason {
                capability = .protectedReadOnly(reason: protectionReason)
            } else {
                switch kind {
                case .userLaunchAgent:
                    capability = .directToggleAndTrash
                case .globalLaunchAgent:
                    capability = .directToggleAdminTrash
                case .globalLaunchDaemon:
                    capability = .adminToggleAndTrash
                case .systemLaunchAgent, .systemLaunchDaemon:
                    capability = .protectedReadOnly(reason: "Apple 系统核心服务")
                default:
                    capability = .protectedReadOnly(reason: "只读")
                }
            }

            let displayName = Self.resolveDisplayName(
                label: parsed.label,
                executablePath: parsed.executablePath,
                appBundlePath: appBundlePath
            )

            result.append(
                StartupItem(
                    id: "\(kind.rawValue)::\(fileURL.standardizedFileURL.path)",
                    displayName: displayName,
                    label: parsed.label,
                    kind: kind,
                    groupCategory: (kind == .systemLaunchAgent || kind == .systemLaunchDaemon) ? .systemProtected : kind.groupCategory,
                    plistURL: fileURL.standardizedFileURL,
                    executablePath: parsed.executablePath,
                    programArguments: parsed.programArguments,
                    appBundlePath: appBundlePath,
                    isEnabled: isEnabled,
                    runtime: runtime,
                    triggers: parsed.triggers,
                    isOrphan: parsed.isOrphan,
                    capability: capability,
                    protectionReason: protectionReason
                )
            )
        }
        return result
    }

    private func scanLegacyLoginItems(
        runningProcesses: [ProcessEntry]
    ) -> ([StartupItem], LoginItemsAccessStatus) {
        let script = """
        tell application "System Events"
            set outLines to {}
            repeat with itemRef in every login item
                set itemName to ""
                set itemPath to ""
                set itemHidden to "false"
                try
                    set itemName to (name of itemRef as text)
                end try
                try
                    set rawPath to path of itemRef
                    if rawPath is not missing value then set itemPath to (rawPath as text)
                end try
                try
                    set itemHidden to (hidden of itemRef as text)
                end try
                set end of outLines to (itemName & tab & itemPath & tab & itemHidden)
            end repeat
            set AppleScript's text item delimiters to linefeed
            return outLines as text
        end tell
        """

        let res = commandRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", script],
            timeoutSeconds: 4.0
        )

        if res.timedOut {
            return ([], .unavailable("读取登录项超时"))
        }

        if res.exitCode != 0 {
            let err = res.stderr.lowercased()
            if err.contains("-1743") || err.contains("not authorized") || err.contains("不允许") || err.contains("权限") {
                return ([], .permissionDenied)
            }
            return ([], .unavailable(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        let entries = StartupLaunchctlParser.parseLoginItemsOutput(res.stdout)
        let fm = FileManager.default
        let items: [StartupItem] = entries.map { entry in
            let cleanPath = entry.path
            let isOrphan = cleanPath.map { !$0.isEmpty && !fm.fileExists(atPath: $0) } ?? false
            let appBundlePath = cleanPath.flatMap { path -> String? in
                if path.hasSuffix(".app") { return path }
                return SystemMonitorSampler.outermostAppBundlePath(from: path)
            }
            let isRunning: Int32? = {
                guard let bundle = appBundlePath else { return nil }
                let prefix = bundle.hasSuffix("/") ? bundle : bundle + "/"
                return runningProcesses.first(where: { $0.appBundlePath == bundle || $0.executablePath.hasPrefix(prefix) })?.pid
            }()

            return StartupItem(
                id: "legacyLoginItem::\(entry.name)::\(cleanPath ?? "")",
                displayName: entry.name,
                label: entry.name,
                kind: .legacyLoginItem,
                groupCategory: .loginItems,
                plistURL: nil,
                executablePath: cleanPath,
                programArguments: [],
                appBundlePath: appBundlePath,
                isEnabled: true,
                runtime: StartupRuntimeState(isRunning: isRunning != nil, pid: isRunning, lastExitStatus: nil),
                triggers: StartupTriggerSummary(runAtLoad: true),
                isOrphan: isOrphan,
                capability: .directRemoveLoginItem,
                protectionReason: nil
            )
        }
        return (items, .available)
    }

    private func scanEmbeddedAppHelpers(
        seenLaunchLabels: Set<String>,
        userDisabledMap: [String: Bool],
        launchctlStates: [String: StartupRuntimeState],
        runningProcesses: [ProcessEntry]
    ) -> [StartupItem] {
        let fm = FileManager.default
        var results: [StartupItem] = []
        var seenIDs = Set<String>()

        for appsDir in applicationsDirectories {
            guard let appURLs = try? fm.contentsOfDirectory(
                at: appsDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for appURL in appURLs where appURL.pathExtension.lowercased() == "app" {
                let appBundleID = Bundle(url: appURL)?.bundleIdentifier?.lowercased()
                if appBundleID == "com.local.diskguard" { continue }

                let parentAppName = appURL.deletingPathExtension().lastPathComponent

                // 1. Contents/Library/LoginItems/*.app
                let loginItemsDir = appURL.appendingPathComponent("Contents/Library/LoginItems")
                if let helpers = try? fm.contentsOfDirectory(
                    at: loginItemsDir,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for helperURL in helpers where helperURL.pathExtension.lowercased() == "app" {
                        let helperBundle = Bundle(url: helperURL)
                        let helperID = helperBundle?.bundleIdentifier ?? helperURL.deletingPathExtension().lastPathComponent
                        let itemID = "embeddedLoginItem::\(helperID)"
                        guard seenIDs.insert(itemID).inserted else { continue }

                        let runtime = StartupProcessMatcher.matchRuntime(
                            label: helperID,
                            executablePath: helperBundle?.executablePath,
                            appBundlePath: helperURL.path,
                            isEmbeddedHelper: true,
                            launchctlStates: launchctlStates,
                            runningProcesses: runningProcesses
                        )

                        let isLoadedInLaunchctl = (launchctlStates[helperID] != nil)
                        let disabledOverride = userDisabledMap[helperID]
                        // Skip dormant bundled helpers that are neither running nor active in launchd.
                        guard runtime.isRunning || isLoadedInLaunchctl || disabledOverride == false else {
                            continue
                        }

                        results.append(
                            StartupItem(
                                id: itemID,
                                displayName: "\(parentAppName) (\(helperURL.deletingPathExtension().lastPathComponent))",
                                label: helperID,
                                kind: .embeddedLoginItem,
                                groupCategory: .loginItems,
                                plistURL: nil,
                                executablePath: helperBundle?.executablePath ?? helperURL.path,
                                programArguments: [],
                                appBundlePath: appURL.path,
                                isEnabled: disabledOverride.map { !$0 } ?? true,
                                runtime: runtime,
                                triggers: StartupTriggerSummary(),
                                isOrphan: false,
                                capability: .openSystemSettings,
                                protectionReason: nil
                            )
                        )
                    }
                }

                // 2. Contents/Library/LaunchAgents/*.plist
                let embeddedAgentsDir = appURL.appendingPathComponent("Contents/Library/LaunchAgents")
                if let agentPlists = try? fm.contentsOfDirectory(
                    at: embeddedAgentsDir,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for plistURL in agentPlists where plistURL.pathExtension.lowercased() == "plist" {
                        guard let data = try? Data(contentsOf: plistURL),
                              let parsed = StartupPlistParser.parse(
                                data: data,
                                fileURL: plistURL,
                                homeDirectory: safetyGuard.homeDirectory
                              ) else {
                            continue
                        }
                        if seenLaunchLabels.contains(parsed.label.lowercased()) { continue }
                        let itemID = "embeddedLaunchAgent::\(parsed.label)"
                        guard seenIDs.insert(itemID).inserted else { continue }

                        let resolvedExec: String? = {
                            guard let exec = parsed.executablePath else { return nil }
                            if exec.hasPrefix("/") { return exec }
                            return appURL.appendingPathComponent("Contents/MacOS").appendingPathComponent(exec).path
                        }()

                        let runtime = StartupProcessMatcher.matchRuntime(
                            label: parsed.label,
                            executablePath: resolvedExec,
                            appBundlePath: appURL.path,
                            isEmbeddedHelper: false,
                            launchctlStates: launchctlStates,
                            runningProcesses: runningProcesses
                        )

                        let isLoadedInLaunchctl = (launchctlStates[parsed.label] != nil)
                        let disabledOverride = userDisabledMap[parsed.label]
                        guard runtime.isRunning || isLoadedInLaunchctl || disabledOverride == false else {
                            continue
                        }

                        results.append(
                            StartupItem(
                                id: itemID,
                                displayName: "\(parentAppName) 后台服务",
                                label: parsed.label,
                                kind: .embeddedLoginItem,
                                groupCategory: .loginItems,
                                plistURL: plistURL,
                                executablePath: resolvedExec,
                                programArguments: parsed.programArguments,
                                appBundlePath: appURL.path,
                                isEnabled: disabledOverride.map { !$0 } ?? true,
                                runtime: runtime,
                                triggers: parsed.triggers,
                                isOrphan: false,
                                capability: .openSystemSettings,
                                protectionReason: nil
                            )
                        )
                    }
                }
            }
        }
        return results
    }

    private func resolveAppBundlePath(
        executablePath: String?,
        associatedBundleIdentifiers: [String]
    ) -> String? {
        if let execPath = executablePath,
           let bundlePath = SystemMonitorSampler.outermostAppBundlePath(from: execPath),
           FileManager.default.fileExists(atPath: bundlePath) {
            return bundlePath
        }
        for bundleID in associatedBundleIdentifiers {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return url.path
            }
        }
        return nil
    }

    public static func resolveDisplayName(
        label: String,
        executablePath: String?,
        appBundlePath: String?
    ) -> String {
        if let appBundlePath {
            let bundleName = URL(fileURLWithPath: appBundlePath).deletingPathExtension().lastPathComponent
            if !bundleName.isEmpty {
                return bundleName
            }
        }
        if let executablePath, !executablePath.isEmpty {
            let execName = URL(fileURLWithPath: executablePath).lastPathComponent
            if !execName.isEmpty && execName != "sh" && execName != "bash" && execName != "zsh" {
                return execName
            }
        }
        return label
    }

    public static func sortItems(_ items: [StartupItem]) -> [StartupItem] {
        items.sorted { lhs, rhs in
            if lhs.runtime.isRunning != rhs.runtime.isRunning {
                return lhs.runtime.isRunning && !rhs.runtime.isRunning
            }
            if lhs.isOrphan != rhs.isOrphan {
                return lhs.isOrphan && !rhs.isOrphan
            }
            let lhsEnabled = lhs.isEnabled ?? false
            let rhsEnabled = rhs.isEnabled ?? false
            if lhsEnabled != rhsEnabled {
                return lhsEnabled && !rhsEnabled
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }
}

public final class StartupItemController: Sendable {
    public let safetyGuard: StartupSafetyGuard
    public let commandRunner: any CommandExecution
    public let uid: uid_t
    public let gid: gid_t

    public init(
        safetyGuard: StartupSafetyGuard = StartupSafetyGuard(),
        commandRunner: any CommandExecution = ProcessCommandRunner(),
        uid: uid_t = getuid(),
        gid: gid_t = getgid()
    ) {
        self.safetyGuard = safetyGuard
        self.commandRunner = commandRunner
        self.uid = uid
        self.gid = gid
    }

    public func setEnabled(_ enabled: Bool, item: StartupItem) -> StartupMutationOutcome {
        if item.isProtected {
            return .rejected("受保护的必要启动项禁止修改：\(item.protectionReason ?? item.displayName)")
        }

        guard let plistURL = item.plistURL else {
            return .rejected("缺少启动项配置文件路径")
        }

        let canonicalPlist: URL
        do {
            canonicalPlist = try safetyGuard.validatePlistMutation(
                plistURL: plistURL,
                kind: item.kind,
                label: item.label,
                isTrashAction: false
            )
        } catch let rejection as StartupGuardRejection {
            return .rejected(rejection.description)
        } catch {
            return .rejected(error.localizedDescription)
        }

        switch item.kind {
        case .userLaunchAgent:
            return toggleUserDomainAgent(enabled: enabled, label: item.label, plistURL: canonicalPlist, displayName: item.displayName, clearPlistDisabledKey: true)

        case .globalLaunchAgent:
            return toggleUserDomainAgent(enabled: enabled, label: item.label, plistURL: canonicalPlist, displayName: item.displayName, clearPlistDisabledKey: false)

        case .globalLaunchDaemon:
            let shell = StartupCommandBuilder.adminToggleDaemonShellCommand(
                label: item.label,
                plistPath: canonicalPlist.path,
                enable: enabled
            )
            return runAdminShellCommand(
                shell,
                successMessage: enabled
                    ? "已启用系统守护进程「\(item.displayName)」。"
                    : "已禁用系统守护进程「\(item.displayName)」。"
            )

        default:
            return .rejected("此启动项类型不支持直接开关控制")
        }
    }

    public func moveToTrash(item: StartupItem) -> StartupMutationOutcome {
        if item.isProtected {
            return .rejected("受保护的必要启动项禁止移除：\(item.protectionReason ?? item.displayName)")
        }

        guard let plistURL = item.plistURL else {
            return .rejected("缺少启动项配置文件路径")
        }

        let canonicalPlist: URL
        do {
            canonicalPlist = try safetyGuard.validatePlistMutation(
                plistURL: plistURL,
                kind: item.kind,
                label: item.label,
                isTrashAction: true
            )
        } catch let rejection as StartupGuardRejection {
            return .rejected(rejection.description)
        } catch {
            return .rejected(error.localizedDescription)
        }

        switch item.kind {
        case .userLaunchAgent:
            let target = StartupCommandBuilder.userDomainTarget(uid: uid, label: item.label)
            let domain = StartupCommandBuilder.guiDomain(uid: uid)
            _ = commandRunner.run(executable: "/bin/launchctl", arguments: ["bootout", target], timeoutSeconds: 4.0)
            _ = commandRunner.run(executable: "/bin/launchctl", arguments: ["bootout", domain, canonicalPlist.path], timeoutSeconds: 4.0)
            _ = commandRunner.run(executable: "/bin/launchctl", arguments: ["disable", target], timeoutSeconds: 4.0)

            do {
                let trashDest = StartupSafetyGuard.uniqueTrashDestination(
                    for: canonicalPlist.lastPathComponent,
                    in: safetyGuard.trashDirectory
                )
                try FileManager.default.createDirectory(at: safetyGuard.trashDirectory, withIntermediateDirectories: true)
                var resultingURL: NSURL?
                if safetyGuard.trashDirectory.path == FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").standardizedFileURL.path {
                    try FileManager.default.trashItem(at: canonicalPlist, resultingItemURL: &resultingURL)
                } else {
                    try FileManager.default.moveItem(at: canonicalPlist, to: trashDest)
                }
                return .succeeded(message: "已停止并将「\(item.displayName)」移入废纸篓（\(canonicalPlist.lastPathComponent)）。")
            } catch {
                return .failed("移入废纸篓失败：\(error.localizedDescription)")
            }

        case .globalLaunchAgent, .globalLaunchDaemon:
            let trashDest = StartupSafetyGuard.uniqueTrashDestination(
                for: canonicalPlist.lastPathComponent,
                in: safetyGuard.trashDirectory
            )
            let shell = StartupCommandBuilder.adminTrashPlistShellCommand(
                kind: item.kind,
                uid: uid,
                gid: gid,
                label: item.label,
                plistPath: canonicalPlist.path,
                trashDestinationPath: trashDest.path
            )
            return runAdminShellCommand(
                shell,
                successMessage: "已停止并将「\(item.displayName)」配置移入废纸篓（\(canonicalPlist.lastPathComponent)）。"
            )

        default:
            return .rejected("此启动项类型不支持移入废纸篓")
        }
    }

    public func removeLegacyLoginItem(item: StartupItem) -> StartupMutationOutcome {
        guard item.kind == .legacyLoginItem, !item.isProtected else {
            return .rejected("仅传统登录项支持直接从登录列表移除")
        }

        let escapedName = StartupSafetyGuard.escapeAppleScriptString(item.label)
        let script = """
        tell application "System Events"
            delete (every login item whose name is "\(escapedName)")
        end tell
        """
        let res = commandRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", script],
            timeoutSeconds: 10.0
        )

        if res.timedOut {
            return .failed("移除登录项「\(item.displayName)」超时")
        }
        if res.exitCode != 0 {
            if Self.isCancellationOutput(res.stderr) {
                return .cancelled
            }
            return .failed("移除登录项失败：\(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return .succeeded(message: "已从「登录时打开」列表移除「\(item.displayName)」。")
    }

    private func toggleUserDomainAgent(
        enabled: Bool,
        label: String,
        plistURL: URL,
        displayName: String,
        clearPlistDisabledKey: Bool
    ) -> StartupMutationOutcome {
        let domain = StartupCommandBuilder.guiDomain(uid: uid)
        let target = StartupCommandBuilder.userDomainTarget(uid: uid, label: label)

        if enabled {
            if clearPlistDisabledKey {
                clearDisabledFlagIfPresent(at: plistURL)
            }
            let enableRes = commandRunner.run(
                executable: "/bin/launchctl",
                arguments: ["enable", target],
                timeoutSeconds: 5.0
            )
            if enableRes.exitCode != 0 {
                let errMsg = enableRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return .failed("启用「\(displayName)」失败：\(errMsg.isEmpty ? "exit \(enableRes.exitCode)" : errMsg)")
            }
            _ = commandRunner.run(
                executable: "/bin/launchctl",
                arguments: ["bootstrap", domain, plistURL.path],
                timeoutSeconds: 5.0
            )
            return .succeeded(message: "已启用启动项「\(displayName)」。")
        } else {
            let disableRes = commandRunner.run(
                executable: "/bin/launchctl",
                arguments: ["disable", target],
                timeoutSeconds: 5.0
            )
            if disableRes.exitCode != 0 {
                let errMsg = disableRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return .failed("禁用「\(displayName)」失败：\(errMsg.isEmpty ? "exit \(disableRes.exitCode)" : errMsg)")
            }
            _ = commandRunner.run(
                executable: "/bin/launchctl",
                arguments: ["bootout", target],
                timeoutSeconds: 5.0
            )
            _ = commandRunner.run(
                executable: "/bin/launchctl",
                arguments: ["bootout", domain, plistURL.path],
                timeoutSeconds: 5.0
            )
            return .succeeded(message: "已禁用启动项「\(displayName)」（保留配置文件，可随时恢复）。")
        }
    }

    private func clearDisabledFlagIfPresent(at plistURL: URL) {
        guard let data = try? Data(contentsOf: plistURL),
              let obj = try? PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: nil),
              var dict = obj as? [String: Any],
              dict["Disabled"] != nil else {
            return
        }
        dict.removeValue(forKey: "Disabled")
        if let updated = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
            try? updated.write(to: plistURL, options: .atomic)
        }
    }

    private func runAdminShellCommand(
        _ shellCommand: String,
        successMessage: String
    ) -> StartupMutationOutcome {
        let script = StartupCommandBuilder.appleScriptForAdminShellCommand(shellCommand)
        let res = commandRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", script],
            timeoutSeconds: 120.0
        )

        if res.timedOut {
            return .failed("管理员操作超时")
        }
        if res.exitCode != 0 {
            if Self.isCancellationOutput(res.stderr) {
                return .cancelled
            }
            let detail = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(detail.isEmpty ? "管理员操作未成功（exit \(res.exitCode)）" : detail)
        }
        return .succeeded(message: successMessage)
    }

    public static func isCancellationOutput(_ stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("-128")
            || lower.contains("user canceled")
            || lower.contains("user cancelled")
            || lower.contains("用户已取消")
    }
}
