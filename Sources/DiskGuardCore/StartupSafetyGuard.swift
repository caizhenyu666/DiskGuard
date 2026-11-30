import Foundation
import Darwin

public enum StartupGuardRejection: Error, Equatable, Sendable, CustomStringConvertible {
    case protectedItem(String)
    case invalidLabel(String)
    case symbolicLinkRejected(String)
    case outsideAllowedDirectory(target: String, expected: String)
    case invalidFileExtension(String)
    case doesNotExist(String)
    case unsupportedKind(String)

    public var description: String {
        switch self {
        case .protectedItem(let reason):
            return "受保护的必要启动项（\(reason)），禁止修改或删除"
        case .invalidLabel(let label):
            return "启动项 Label 包含非法字符或格式无效：\(label)"
        case .symbolicLinkRejected(let path):
            return "出于安全限制，拒绝操作符号链接：\(path)"
        case .outsideAllowedDirectory(let target, let expected):
            return "目标文件不在允许的启动项目录内（\(target) vs \(expected)）"
        case .invalidFileExtension(let path):
            return "仅允许操作 .plist 配置文件：\(path)"
        case .doesNotExist(let path):
            return "启动项配置文件不存在：\(path)"
        case .unsupportedKind(let kind):
            return "当前启动项类型不支持此文件操作：\(kind)"
        }
    }
}

public struct StartupSafetyGuard: Sendable {
    public let homeDirectory: URL
    public let globalLaunchAgentsDirectory: URL
    public let globalLaunchDaemonsDirectory: URL
    public let systemLaunchAgentsDirectory: URL
    public let systemLaunchDaemonsDirectory: URL

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        globalLaunchAgentsDirectory: URL = URL(fileURLWithPath: "/Library/LaunchAgents"),
        globalLaunchDaemonsDirectory: URL = URL(fileURLWithPath: "/Library/LaunchDaemons"),
        systemLaunchAgentsDirectory: URL = URL(fileURLWithPath: "/System/Library/LaunchAgents"),
        systemLaunchDaemonsDirectory: URL = URL(fileURLWithPath: "/System/Library/LaunchDaemons")
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.globalLaunchAgentsDirectory = globalLaunchAgentsDirectory.standardizedFileURL
        self.globalLaunchDaemonsDirectory = globalLaunchDaemonsDirectory.standardizedFileURL
        self.systemLaunchAgentsDirectory = systemLaunchAgentsDirectory.standardizedFileURL
        self.systemLaunchDaemonsDirectory = systemLaunchDaemonsDirectory.standardizedFileURL
    }

    public var userLaunchAgentsDirectory: URL {
        homeDirectory.appendingPathComponent("Library/LaunchAgents").standardizedFileURL
    }

    public var trashDirectory: URL {
        homeDirectory.appendingPathComponent(".Trash").standardizedFileURL
    }

    public func protectionReason(
        kind: StartupItemKind,
        label: String,
        plistURL: URL?,
        executablePath: String?
    ) -> String? {
        switch kind {
        case .systemLaunchAgent, .systemLaunchDaemon:
            return "Apple 系统核心服务"
        default:
            break
        }

        if let plistURL {
            let resolvedPath = plistURL.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL.path
            let sysAgents = systemLaunchAgentsDirectory.resolvingSymlinksInPath().standardizedFileURL.path
            let sysDaemons = systemLaunchDaemonsDirectory.resolvingSymlinksInPath().standardizedFileURL.path
            if resolvedPath.hasPrefix(sysAgents + "/")
                || resolvedPath.hasPrefix(sysDaemons + "/")
                || resolvedPath.hasPrefix("/System/")
                || resolvedPath.hasPrefix("/usr/") {
                return "受系统 SIP 保护"
            }
        }

        let lowerLabel = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowerLabel.hasPrefix("com.apple.") {
            return "Apple 系统组件"
        }

        if let executablePath {
            let cleanExec = URL(fileURLWithPath: executablePath).standardizedFileURL.path
            if cleanExec.hasPrefix("/System/Library/") {
                return "Apple 系统核心组件"
            }
        }

        return nil
    }

    public func validateLabel(_ label: String) throws {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed == label, trimmed.count <= 255 else {
            throw StartupGuardRejection.invalidLabel(label)
        }
        guard !trimmed.hasPrefix("-") else {
            throw StartupGuardRejection.invalidLabel(label)
        }
        for scalar in trimmed.unicodeScalars {
            let isASCIIAlphaNum = (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
            let isAllowedPunct = scalar == "." || scalar == "_" || scalar == "-"
            guard isASCIIAlphaNum || isAllowedPunct else {
                throw StartupGuardRejection.invalidLabel(label)
            }
        }
    }

    public func allowedDirectory(for kind: StartupItemKind) -> URL? {
        switch kind {
        case .userLaunchAgent:
            return userLaunchAgentsDirectory
        case .globalLaunchAgent:
            return globalLaunchAgentsDirectory
        case .globalLaunchDaemon:
            return globalLaunchDaemonsDirectory
        default:
            return nil
        }
    }

    @discardableResult
    public func validatePlistMutation(
        plistURL: URL,
        kind: StartupItemKind,
        label: String,
        isTrashAction: Bool
    ) throws -> URL {
        if let reason = protectionReason(kind: kind, label: label, plistURL: plistURL, executablePath: nil) {
            throw StartupGuardRejection.protectedItem(reason)
        }

        if isTrashAction && label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "com.local.diskguard" {
            throw StartupGuardRejection.protectedItem("DiskGuard 本应用受保护")
        }

        try validateLabel(label)

        guard let expectedDirectory = allowedDirectory(for: kind) else {
            throw StartupGuardRejection.unsupportedKind(kind.displayName)
        }

        let standardizedTarget = plistURL.standardizedFileURL
        var st = stat()
        guard lstat(standardizedTarget.path, &st) == 0 else {
            throw StartupGuardRejection.doesNotExist(standardizedTarget.path)
        }

        let fileType = st.st_mode & S_IFMT
        if fileType == S_IFLNK {
            throw StartupGuardRejection.symbolicLinkRejected(standardizedTarget.path)
        }
        guard fileType == S_IFREG else {
            throw StartupGuardRejection.outsideAllowedDirectory(
                target: standardizedTarget.path,
                expected: expectedDirectory.path
            )
        }

        let canonicalTarget = standardizedTarget.resolvingSymlinksInPath().standardizedFileURL
        let canonicalExpected = expectedDirectory.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL

        guard canonicalTarget.deletingLastPathComponent().path == canonicalExpected.path else {
            throw StartupGuardRejection.outsideAllowedDirectory(
                target: canonicalTarget.path,
                expected: canonicalExpected.path
            )
        }

        guard canonicalTarget.pathExtension.lowercased() == "plist" else {
            throw StartupGuardRejection.invalidFileExtension(canonicalTarget.path)
        }

        return canonicalTarget
    }

    public static func singleQuoteShellArg(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func escapeAppleScriptString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    public static func uniqueTrashDestination(
        for fileName: String,
        in trashDirectory: URL,
        fileManager: FileManager = .default
    ) -> URL {
        let candidate = trashDirectory.appendingPathComponent(fileName)
        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }

        let nsName = fileName as NSString
        let ext = nsName.pathExtension
        let stem = ext.isEmpty ? fileName : nsName.deletingPathExtension
        let timestamp = Int(Date().timeIntervalSince1970)

        for index in 0..<100 {
            let suffix = index == 0 ? "\(timestamp)" : "\(timestamp)-\(index)"
            let nextName = ext.isEmpty ? "\(stem) \(suffix)" : "\(stem) \(suffix).\(ext)"
            let nextURL = trashDirectory.appendingPathComponent(nextName)
            if !fileManager.fileExists(atPath: nextURL.path) {
                return nextURL
            }
        }

        let fallbackName = ext.isEmpty ? "\(stem)-\(UUID().uuidString)" : "\(stem)-\(UUID().uuidString).\(ext)"
        return trashDirectory.appendingPathComponent(fallbackName)
    }
}
