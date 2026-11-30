import Foundation

public enum StartupItemKind: String, CaseIterable, Sendable, Identifiable, Hashable {
    case userLaunchAgent
    case globalLaunchAgent
    case globalLaunchDaemon
    case legacyLoginItem
    case appSelfLoginItem
    case embeddedLoginItem
    case systemLaunchAgent
    case systemLaunchDaemon

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .userLaunchAgent: return "用户代理 (LaunchAgent)"
        case .globalLaunchAgent: return "全局代理 (LaunchAgent)"
        case .globalLaunchDaemon: return "系统守护进程 (LaunchDaemon)"
        case .legacyLoginItem: return "传统登录项"
        case .appSelfLoginItem: return "本应用登录项"
        case .embeddedLoginItem: return "应用内置后台/登录项"
        case .systemLaunchAgent: return "系统核心代理"
        case .systemLaunchDaemon: return "系统核心守护进程"
        }
    }

    public var shortTag: String {
        switch self {
        case .userLaunchAgent: return "用户代理"
        case .globalLaunchAgent: return "全局代理"
        case .globalLaunchDaemon: return "全局守护"
        case .legacyLoginItem: return "登录时打开"
        case .appSelfLoginItem: return "本应用"
        case .embeddedLoginItem: return "系统设置托管"
        case .systemLaunchAgent: return "系统代理"
        case .systemLaunchDaemon: return "系统守护"
        }
    }

    public var groupCategory: StartupGroupCategory {
        switch self {
        case .userLaunchAgent:
            return .userAgents
        case .globalLaunchAgent, .globalLaunchDaemon:
            return .globalServices
        case .legacyLoginItem, .appSelfLoginItem, .embeddedLoginItem:
            return .loginItems
        case .systemLaunchAgent, .systemLaunchDaemon:
            return .systemProtected
        }
    }
}

public enum StartupGroupCategory: String, CaseIterable, Sendable, Identifiable, Hashable {
    case userAgents
    case globalServices
    case loginItems
    case systemProtected

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .userAgents:
            return "用户后台自启 · ~/Library/LaunchAgents"
        case .globalServices:
            return "全局后台服务 · /Library/LaunchAgents & LaunchDaemons"
        case .loginItems:
            return "应用登录项 · 登录时打开 / 系统设置托管"
        case .systemProtected:
            return "受保护的必要系统项 · 仅查看不可操作"
        }
    }

    public var subtitle: String {
        switch self {
        case .userAgents:
            return "当前用户登录时由 launchd 拉起，可免密直接启停或移入废纸篓"
        case .globalServices:
            return "对所有用户生效；全局守护进程与文件移除需管理员认证"
        case .loginItems:
            return "传统「登录时打开」及已激活的 App 内置登录项（系统设置「App 后台活动」同时涵盖上方用户/全局服务）"
        case .systemProtected:
            return "macOS 系统核心组件与受保护服务，已锁定禁止禁用或删除"
        }
    }

    public var icon: String {
        switch self {
        case .userAgents: return "person.crop.circle.badge.clock"
        case .globalServices: return "server.rack"
        case .loginItems: return "app.badge.checkmark"
        case .systemProtected: return "lock.shield.fill"
        }
    }

    public var isDefaultCollapsed: Bool {
        self == .systemProtected
    }
}

public enum StartupControlCapability: Sendable, Equatable, Hashable {
    case directToggleAndTrash
    case directToggleAdminTrash
    case adminToggleAndTrash
    case directRemoveLoginItem
    case selfLoginToggle
    case openSystemSettings
    case protectedReadOnly(reason: String)
}

public struct StartupTriggerSummary: Sendable, Equatable, Hashable {
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let startIntervalSeconds: Int?
    public let hasCalendarSchedule: Bool

    public init(
        runAtLoad: Bool = false,
        keepAlive: Bool = false,
        startIntervalSeconds: Int? = nil,
        hasCalendarSchedule: Bool = false
    ) {
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.startIntervalSeconds = startIntervalSeconds
        self.hasCalendarSchedule = hasCalendarSchedule
    }

    public var badges: [String] {
        var result: [String] = []
        if keepAlive { result.append("常驻保活") }
        if runAtLoad { result.append("开机自启") }
        if let interval = startIntervalSeconds, interval > 0 {
            result.append("每隔 \(interval)s")
        } else if hasCalendarSchedule {
            result.append("定时任务")
        }
        return result
    }
}

public struct StartupRuntimeState: Sendable, Equatable, Hashable {
    public let isRunning: Bool
    public let pid: Int32?
    public let lastExitStatus: Int32?

    public init(isRunning: Bool = false, pid: Int32? = nil, lastExitStatus: Int32? = nil) {
        self.isRunning = isRunning
        self.pid = pid
        self.lastExitStatus = lastExitStatus
    }
}

public struct StartupItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let displayName: String
    public let label: String
    public let kind: StartupItemKind
    public let groupCategory: StartupGroupCategory
    public let plistURL: URL?
    public let executablePath: String?
    public let programArguments: [String]
    public let appBundlePath: String?
    public let isEnabled: Bool?
    public let runtime: StartupRuntimeState
    public let triggers: StartupTriggerSummary
    public let isOrphan: Bool
    public let capability: StartupControlCapability
    public let protectionReason: String?

    public init(
        id: String,
        displayName: String,
        label: String,
        kind: StartupItemKind,
        groupCategory: StartupGroupCategory? = nil,
        plistURL: URL? = nil,
        executablePath: String? = nil,
        programArguments: [String] = [],
        appBundlePath: String? = nil,
        isEnabled: Bool? = nil,
        runtime: StartupRuntimeState = StartupRuntimeState(),
        triggers: StartupTriggerSummary = StartupTriggerSummary(),
        isOrphan: Bool = false,
        capability: StartupControlCapability,
        protectionReason: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.label = label
        self.kind = kind
        self.groupCategory = groupCategory ?? (protectionReason != nil ? .systemProtected : kind.groupCategory)
        self.plistURL = plistURL
        self.executablePath = executablePath
        self.programArguments = programArguments
        self.appBundlePath = appBundlePath
        self.isEnabled = isEnabled
        self.runtime = runtime
        self.triggers = triggers
        self.isOrphan = isOrphan
        self.capability = capability
        self.protectionReason = protectionReason
    }

    public var isProtected: Bool {
        if case .protectedReadOnly = capability { return true }
        return protectionReason != nil || groupCategory == .systemProtected
    }

    public var isThirdParty: Bool {
        !isProtected
    }

    public var canToggle: Bool {
        switch capability {
        case .directToggleAndTrash, .directToggleAdminTrash, .adminToggleAndTrash, .selfLoginToggle:
            return true
        case .directRemoveLoginItem, .openSystemSettings, .protectedReadOnly:
            return false
        }
    }

    public var canTrash: Bool {
        switch capability {
        case .directToggleAndTrash, .directToggleAdminTrash, .adminToggleAndTrash:
            return plistURL != nil
        case .directRemoveLoginItem, .selfLoginToggle, .openSystemSettings, .protectedReadOnly:
            return false
        }
    }

    public var canRemoveLoginItem: Bool {
        if case .directRemoveLoginItem = capability {
            return true
        }
        return false
    }

    public var requiresAdminForToggle: Bool {
        if case .adminToggleAndTrash = capability {
            return true
        }
        return false
    }

    public var requiresAdminForTrash: Bool {
        switch capability {
        case .directToggleAdminTrash, .adminToggleAndTrash:
            return true
        default:
            return false
        }
    }

    public var displayPath: String {
        if let plistURL {
            return DiskByteFormatter.compactPath(plistURL)
        }
        if let executablePath, !executablePath.isEmpty {
            return DiskByteFormatter.compactPath(URL(fileURLWithPath: executablePath))
        }
        if let appBundlePath, !appBundlePath.isEmpty {
            return DiskByteFormatter.compactPath(URL(fileURLWithPath: appBundlePath))
        }
        return label
    }

    public var revealURL: URL? {
        if let plistURL { return plistURL }
        if let appBundlePath, !appBundlePath.isEmpty {
            return URL(fileURLWithPath: appBundlePath)
        }
        if let executablePath, !executablePath.isEmpty {
            return URL(fileURLWithPath: executablePath)
        }
        return nil
    }

    public func updating(isEnabled: Bool?, runtime: StartupRuntimeState? = nil) -> StartupItem {
        StartupItem(
            id: id,
            displayName: displayName,
            label: label,
            kind: kind,
            groupCategory: groupCategory,
            plistURL: plistURL,
            executablePath: executablePath,
            programArguments: programArguments,
            appBundlePath: appBundlePath,
            isEnabled: isEnabled,
            runtime: runtime ?? self.runtime,
            triggers: triggers,
            isOrphan: isOrphan,
            capability: capability,
            protectionReason: protectionReason
        )
    }
}

public enum LoginItemsAccessStatus: Sendable, Equatable {
    case available
    case permissionDenied
    case unavailable(String)
}

public struct StartupScanResult: Sendable, Equatable {
    public let items: [StartupItem]
    public let loginItemsAccess: LoginItemsAccessStatus
    public let durationSeconds: TimeInterval

    public init(
        items: [StartupItem],
        loginItemsAccess: LoginItemsAccessStatus,
        durationSeconds: TimeInterval
    ) {
        self.items = items
        self.loginItemsAccess = loginItemsAccess
        self.durationSeconds = durationSeconds
    }
}

public enum StartupMutationOutcome: Sendable, Equatable {
    case succeeded(message: String)
    case cancelled
    case rejected(String)
    case failed(String)
}
