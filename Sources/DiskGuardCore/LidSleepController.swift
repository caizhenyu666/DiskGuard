import Foundation

public struct LidSleepStatus: Sendable, Equatable {
    public let isSleepDisabled: Bool
    public let isPasswordlessAuthorized: Bool
    public let managedByDiskGuard: Bool

    public init(
        isSleepDisabled: Bool = false,
        isPasswordlessAuthorized: Bool = false,
        managedByDiskGuard: Bool = false
    ) {
        self.isSleepDisabled = isSleepDisabled
        self.isPasswordlessAuthorized = isPasswordlessAuthorized
        self.managedByDiskGuard = managedByDiskGuard
    }

    public static let `default` = LidSleepStatus()
}

public struct LidSleepActionResult: Sendable, Equatable {
    public let status: LidSleepStatus
    public let succeeded: Bool
    public let usedAdminPrompt: Bool
    public let userCancelled: Bool
    public let errorMessage: String?

    public init(
        status: LidSleepStatus,
        succeeded: Bool,
        usedAdminPrompt: Bool = false,
        userCancelled: Bool = false,
        errorMessage: String? = nil
    ) {
        self.status = status
        self.succeeded = succeeded
        self.usedAdminPrompt = usedAdminPrompt
        self.userCancelled = userCancelled
        self.errorMessage = errorMessage
    }
}

public enum LidSleepCommandBuilder {
    public static let sudoersDirectoryPath = "/private/etc/sudoers.d"
    public static let sudoersFilePath = "/private/etc/sudoers.d/diskguard-pmset"
    public static let pmsetPath = "/usr/bin/pmset"
    public static let sudoPath = "/usr/bin/sudo"
    public static let visudoPath = "/usr/sbin/visudo"
    public static let osascriptPath = "/usr/bin/osascript"

    public static func isValidUsername(_ username: String) -> Bool {
        guard !username.isEmpty, username.count <= 64 else { return false }
        guard !username.hasPrefix("-") else { return false }
        for scalar in username.unicodeScalars {
            let valid = (scalar.value >= 0x30 && scalar.value <= 0x39) // 0-9
                || (scalar.value >= 0x41 && scalar.value <= 0x5A)     // A-Z
                || (scalar.value >= 0x61 && scalar.value <= 0x7A)     // a-z
                || scalar == "." || scalar == "_" || scalar == "-"
            if !valid {
                return false
            }
        }
        return true
    }

    public static func sudoersRuleLines(username: String) -> [String]? {
        guard isValidUsername(username) else { return nil }
        return [
            "# Managed by DiskGuard: passwordless lid-close sleep toggle (pmset disablesleep only)",
            "\(username) ALL=(root) NOPASSWD: \(pmsetPath) -a disablesleep 0",
            "\(username) ALL=(root) NOPASSWD: \(pmsetPath) -a disablesleep 1"
        ]
    }

    public static func sudoersRuleContent(username: String) -> String? {
        guard let lines = sudoersRuleLines(username: username) else { return nil }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func parseSleepDisabled(fromPmsetOutput output: String) -> Bool {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let tokens = rawLine.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard tokens.count >= 2 else { continue }
            if tokens[0].lowercased() == "sleepdisabled" {
                return tokens[1] == "1"
            }
        }
        return false
    }

    public static func installSudoersAndSetSleepCommand(
        username: String,
        disableSleep: Bool?
    ) -> String? {
        guard let lines = sudoersRuleLines(username: username) else { return nil }
        let quotedLines = lines.map(StartupSafetyGuard.singleQuoteShellArg).joined(separator: " ")
        let quotedDir = StartupSafetyGuard.singleQuoteShellArg(sudoersDirectoryPath)
        let quotedTarget = StartupSafetyGuard.singleQuoteShellArg(sudoersFilePath)
        let quotedTemplate = StartupSafetyGuard.singleQuoteShellArg("\(sudoersDirectoryPath)/.diskguard-pmset.XXXXXX")

        var command = "set -e; umask 0277; "
            + "[ -d \(quotedDir) ] || /bin/mkdir -p \(quotedDir); "
            + "tmp=$(/usr/bin/mktemp \(quotedTemplate)); "
            + "trap '/bin/rm -f \"$tmp\"' EXIT; "
            + "printf '%s\\n' \(quotedLines) > \"$tmp\"; "
            + "/bin/chmod 0440 \"$tmp\"; "
            + "/usr/sbin/chown root:wheel \"$tmp\"; "
            + "\(visudoPath) -cf \"$tmp\" >/dev/null 2>&1; "
            + "/bin/mv -f \"$tmp\" \(quotedTarget)"

        if let disableSleep {
            let flag = disableSleep ? "1" : "0"
            command += "; \(pmsetPath) -a disablesleep \(flag)"
        }
        return command
    }

    public static func revokeSudoersAndRestoreSleepCommand(restoreSleep: Bool) -> String {
        let quotedTarget = StartupSafetyGuard.singleQuoteShellArg(sudoersFilePath)
        if restoreSleep {
            return "\(pmsetPath) -a disablesleep 0; /bin/rm -f \(quotedTarget)"
        }
        return "/bin/rm -f \(quotedTarget)"
    }

    public static func directPmsetAdminCommand(disableSleep: Bool) -> String {
        "\(pmsetPath) -a disablesleep \(disableSleep ? "1" : "0")"
    }

    public static func isAdminCancelledError(_ stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("-128")
            || lower.contains("user canceled")
            || lower.contains("user cancelled")
            || stderr.contains("用户已取消")
    }

    public static func isSudoPasswordRequired(_ stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("password is required")
            || lower.contains("no tty present")
            || lower.contains("not allowed to execute")
    }
}

public enum KeepAwakeSafetyEvaluator {
    public static let defaultLowBatteryThresholdPercent = 15

    public static func shouldArmLowBatteryGuard(
        battery: BatteryStats?,
        thresholdPercent: Int = defaultLowBatteryThresholdPercent
    ) -> Bool {
        guard let battery else { return true }
        if battery.isPluggedIn {
            return true
        }
        return battery.currentPercent > thresholdPercent
    }

    public static func shouldAutoRestoreForLowBattery(
        isKeepAwakeActive: Bool,
        isLidSleepDisabled: Bool,
        lidManagedByDiskGuard: Bool,
        protectionEnabled: Bool,
        lowBatteryGuardArmed: Bool,
        thresholdPercent: Int = defaultLowBatteryThresholdPercent,
        battery: BatteryStats?
    ) -> Bool {
        guard protectionEnabled, lowBatteryGuardArmed else { return false }
        guard isKeepAwakeActive || (isLidSleepDisabled && lidManagedByDiskGuard) else { return false }
        guard let battery else { return false }
        guard !battery.isPluggedIn else { return false }
        return battery.currentPercent <= thresholdPercent
    }
}

public final class LidSleepController: Sendable {
    public let commandRunner: any CommandExecution
    public let username: String

    public init(
        commandRunner: any CommandExecution = ProcessCommandRunner(),
        username: String = NSUserName()
    ) {
        self.commandRunner = commandRunner
        self.username = username
    }

    public func readSystemSleepDisabled() -> Bool {
        let result = commandRunner.run(
            executable: LidSleepCommandBuilder.pmsetPath,
            arguments: ["-g"],
            timeoutSeconds: 3.0
        )
        guard result.exitCode == 0 else {
            return false
        }
        return LidSleepCommandBuilder.parseSleepDisabled(fromPmsetOutput: result.stdout)
    }

    public func setLidSleepDisabled(
        _ disabled: Bool,
        allowInteractiveAuth: Bool,
        previouslyManagedByDiskGuard: Bool = false
    ) -> LidSleepActionResult {
        let flag = disabled ? "1" : "0"

        // 1. Fast path: try passwordless sudo (-n) first. Zero prompts once authorized.
        let fastResult = commandRunner.run(
            executable: LidSleepCommandBuilder.sudoPath,
            arguments: ["-n", LidSleepCommandBuilder.pmsetPath, "-a", "disablesleep", flag],
            timeoutSeconds: 5.0
        )
        if fastResult.exitCode == 0 && !fastResult.timedOut {
            return LidSleepActionResult(
                status: LidSleepStatus(
                    isSleepDisabled: disabled,
                    isPasswordlessAuthorized: true,
                    managedByDiskGuard: disabled
                ),
                succeeded: true,
                usedAdminPrompt: false
            )
        }

        // 2. Non-interactive mode (timer expiration / low-battery protection / quit) never pops prompts.
        if !allowInteractiveAuth {
            let actualDisabled = readSystemSleepDisabled()
            let authMissing = LidSleepCommandBuilder.isSudoPasswordRequired(fastResult.stderr)
            let detail = fastResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return LidSleepActionResult(
                status: LidSleepStatus(
                    isSleepDisabled: actualDisabled,
                    isPasswordlessAuthorized: !authMissing,
                    managedByDiskGuard: actualDisabled ? previouslyManagedByDiskGuard : false
                ),
                succeeded: actualDisabled == disabled,
                usedAdminPrompt: false,
                errorMessage: detail.isEmpty ? "未配置免密授权，无法静默切换合盖休眠。" : detail
            )
        }

        // 3. Interactive admin authorization via macOS Touch ID / password dialog.
        if disabled {
            guard let shellCommand = LidSleepCommandBuilder.installSudoersAndSetSleepCommand(
                username: username,
                disableSleep: true
            ) else {
                return LidSleepActionResult(
                    status: LidSleepStatus(
                        isSleepDisabled: readSystemSleepDisabled(),
                        isPasswordlessAuthorized: false,
                        managedByDiskGuard: previouslyManagedByDiskGuard
                    ),
                    succeeded: false,
                    usedAdminPrompt: false,
                    errorMessage: "当前系统用户名格式不支持写入免密规则：\(username)"
                )
            }

            let script = StartupCommandBuilder.appleScriptForAdminShellCommand(shellCommand)
            let adminResult = commandRunner.run(
                executable: LidSleepCommandBuilder.osascriptPath,
                arguments: ["-e", script],
                timeoutSeconds: 60.0
            )
            if adminResult.exitCode == 0 && !adminResult.timedOut {
                return LidSleepActionResult(
                    status: LidSleepStatus(
                        isSleepDisabled: true,
                        isPasswordlessAuthorized: true,
                        managedByDiskGuard: true
                    ),
                    succeeded: true,
                    usedAdminPrompt: true
                )
            }

            let cancelled = LidSleepCommandBuilder.isAdminCancelledError(adminResult.stderr)
            let actualDisabled = readSystemSleepDisabled()
            let message: String
            if cancelled {
                message = "已取消管理员授权，合盖不休眠未启用。"
            } else if adminResult.timedOut {
                message = "等待管理员授权超时。"
            } else {
                let err = adminResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                message = err.isEmpty ? "启用合盖不休眠失败（退出码 \(adminResult.exitCode)）。" : err
            }
            return LidSleepActionResult(
                status: LidSleepStatus(
                    isSleepDisabled: actualDisabled,
                    isPasswordlessAuthorized: false,
                    managedByDiskGuard: actualDisabled ? previouslyManagedByDiskGuard : false
                ),
                succeeded: false,
                usedAdminPrompt: true,
                userCancelled: cancelled,
                errorMessage: message
            )
        } else {
            // Restoring normal sleep when passwordless sudo isn't present: direct pmset admin prompt.
            let shellCommand = LidSleepCommandBuilder.directPmsetAdminCommand(disableSleep: false)
            let script = StartupCommandBuilder.appleScriptForAdminShellCommand(shellCommand)
            let adminResult = commandRunner.run(
                executable: LidSleepCommandBuilder.osascriptPath,
                arguments: ["-e", script],
                timeoutSeconds: 60.0
            )
            if adminResult.exitCode == 0 && !adminResult.timedOut {
                return LidSleepActionResult(
                    status: LidSleepStatus(
                        isSleepDisabled: false,
                        isPasswordlessAuthorized: false,
                        managedByDiskGuard: false
                    ),
                    succeeded: true,
                    usedAdminPrompt: true
                )
            }

            let cancelled = LidSleepCommandBuilder.isAdminCancelledError(adminResult.stderr)
            let actualDisabled = readSystemSleepDisabled()
            let err = adminResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return LidSleepActionResult(
                status: LidSleepStatus(
                    isSleepDisabled: actualDisabled,
                    isPasswordlessAuthorized: false,
                    managedByDiskGuard: actualDisabled ? previouslyManagedByDiskGuard : false
                ),
                succeeded: false,
                usedAdminPrompt: true,
                userCancelled: cancelled,
                errorMessage: cancelled ? "已取消恢复合盖休眠授权。" : (err.isEmpty ? "恢复合盖休眠失败。" : err)
            )
        }
    }

    public func revokePasswordlessAuthorization(restoreNormalSleep: Bool = true) -> LidSleepActionResult {
        let shellCommand = LidSleepCommandBuilder.revokeSudoersAndRestoreSleepCommand(
            restoreSleep: restoreNormalSleep
        )
        let script = StartupCommandBuilder.appleScriptForAdminShellCommand(shellCommand)
        let result = commandRunner.run(
            executable: LidSleepCommandBuilder.osascriptPath,
            arguments: ["-e", script],
            timeoutSeconds: 60.0
        )

        if result.exitCode == 0 && !result.timedOut {
            let isDisabled = restoreNormalSleep ? false : readSystemSleepDisabled()
            return LidSleepActionResult(
                status: LidSleepStatus(
                    isSleepDisabled: isDisabled,
                    isPasswordlessAuthorized: false,
                    managedByDiskGuard: false
                ),
                succeeded: true,
                usedAdminPrompt: true
            )
        }

        let cancelled = LidSleepCommandBuilder.isAdminCancelledError(result.stderr)
        let err = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return LidSleepActionResult(
            status: LidSleepStatus(
                isSleepDisabled: readSystemSleepDisabled(),
                isPasswordlessAuthorized: true,
                managedByDiskGuard: false
            ),
            succeeded: false,
            usedAdminPrompt: true,
            userCancelled: cancelled,
            errorMessage: cancelled ? "已取消撤销合盖免密授权。" : (err.isEmpty ? "撤销合盖免密授权失败。" : err)
        )
    }

    @discardableResult
    public func restoreSilentlyOnTermination() -> Bool {
        let result = commandRunner.run(
            executable: LidSleepCommandBuilder.sudoPath,
            arguments: ["-n", LidSleepCommandBuilder.pmsetPath, "-a", "disablesleep", "0"],
            timeoutSeconds: 2.0
        )
        return result.exitCode == 0 && !result.timedOut
    }
}
