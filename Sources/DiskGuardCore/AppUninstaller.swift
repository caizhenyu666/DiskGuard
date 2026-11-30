import Foundation
import AppKit
import Darwin
import os

public enum AppArtifactCategory: String, CaseIterable, Sendable, Identifiable, Hashable {
    case appBundle
    case applicationSupport
    case caches
    case preferences
    case containers
    case groupContainers
    case logs
    case savedState
    case launchAgents

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appBundle: return "应用程序本体"
        case .applicationSupport: return "Application Support"
        case .caches: return "应用缓存 (Caches)"
        case .preferences: return "偏好配置 (Preferences)"
        case .containers: return "沙盒容器 (Containers)"
        case .groupContainers: return "共享容器 (Group Containers)"
        case .logs: return "日志文件 (Logs)"
        case .savedState: return "状态与 Web 存储"
        case .launchAgents: return "后台启动项 (LaunchAgents)"
        }
    }

    public var iconName: String {
        switch self {
        case .appBundle: return "app.badge"
        case .applicationSupport: return "folder.fill"
        case .caches: return "tray.full.fill"
        case .preferences: return "slider.horizontal.3"
        case .containers: return "shippingbox.fill"
        case .groupContainers: return "square.stack.3d.up.fill"
        case .logs: return "doc.text.fill"
        case .savedState: return "clock.arrow.circlepath"
        case .launchAgents: return "power.circle.fill"
        }
    }
}

public enum AppSortOrder: String, CaseIterable, Sendable, Identifiable {
    case sizeDesc
    case nameAsc
    case recentDesc

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sizeDesc: return "按占用大小"
        case .nameAsc: return "按名称"
        case .recentDesc: return "按最近修改"
        }
    }
}

public struct AppRelatedArtifact: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let url: URL
    public let displayName: String
    public let category: AppArtifactCategory
    public let sizeBytes: Int64
    public let isSelectedByDefault: Bool
    public let requiresAdmin: Bool
    public let launchAgentLabel: String?
    public let isProtected: Bool
    public let protectionReason: String?

    public init(
        url: URL,
        displayName: String,
        category: AppArtifactCategory,
        sizeBytes: Int64,
        isSelectedByDefault: Bool = true,
        requiresAdmin: Bool = false,
        launchAgentLabel: String? = nil,
        isProtected: Bool = false,
        protectionReason: String? = nil
    ) {
        let std = url.standardizedFileURL
        self.id = std.path
        self.url = std
        self.displayName = displayName
        self.category = category
        self.sizeBytes = sizeBytes
        self.isSelectedByDefault = isProtected ? false : isSelectedByDefault
        self.requiresAdmin = requiresAdmin
        self.launchAgentLabel = launchAgentLabel
        self.isProtected = isProtected
        self.protectionReason = protectionReason
    }
}

public struct InstalledAppInfo: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let version: String?
    public let bundleURL: URL
    public let bundleSizeBytes: Int64
    public let lastModifiedDate: Date?
    public let isRunning: Bool
    public let runningPIDs: [Int32]
    public let isProtected: Bool
    public let protectionReason: String?
    public var artifacts: [AppRelatedArtifact]
    public var artifactsLoaded: Bool

    public init(
        name: String,
        bundleIdentifier: String?,
        version: String?,
        bundleURL: URL,
        bundleSizeBytes: Int64,
        lastModifiedDate: Date?,
        isRunning: Bool,
        runningPIDs: [Int32],
        isProtected: Bool,
        protectionReason: String?,
        artifacts: [AppRelatedArtifact] = [],
        artifactsLoaded: Bool = false
    ) {
        let std = bundleURL.standardizedFileURL
        self.id = std.path
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.bundleURL = std
        self.bundleSizeBytes = bundleSizeBytes
        self.lastModifiedDate = lastModifiedDate
        self.isRunning = isRunning
        self.runningPIDs = runningPIDs
        self.isProtected = isProtected
        self.protectionReason = protectionReason
        self.artifacts = artifacts
        self.artifactsLoaded = artifactsLoaded
    }

    public var totalKnownBytes: Int64 {
        if artifactsLoaded && !artifacts.isEmpty {
            return artifacts.reduce(0) { $0 + $1.sizeBytes }
        }
        return bundleSizeBytes
    }
}

public struct AppUninstallReport: Sendable, Equatable {
    public let appName: String
    public let trashedCount: Int
    public let skippedCount: Int
    public let reclaimedBytes: Int64
    public let messages: [LogEntry]
    public let cancelledByAdmin: Bool

    public init(
        appName: String,
        trashedCount: Int,
        skippedCount: Int,
        reclaimedBytes: Int64,
        messages: [LogEntry],
        cancelledByAdmin: Bool = false
    ) {
        self.appName = appName
        self.trashedCount = trashedCount
        self.skippedCount = skippedCount
        self.reclaimedBytes = reclaimedBytes
        self.messages = messages
        self.cancelledByAdmin = cancelledByAdmin
    }
}

public enum UninstallerGuardRejection: Error, Equatable, Sendable, CustomStringConvertible {
    case protectedApp(String)
    case protectedPath(String)
    case symbolicLinkRejected(String)
    case outsideAllowedContainer(target: String)
    case containsGitRepository(String)
    case targetEqualsSharedContainer(String)
    case doesNotExist(String)

    public var description: String {
        switch self {
        case .protectedApp(let reason):
            return "受保护应用（\(reason)），禁止卸载"
        case .protectedPath(let path):
            return "命中受保护路径黑名单，拒绝操作：\(path)"
        case .symbolicLinkRejected(let path):
            return "出于安全限制，拒绝跟进符号链接：\(path)"
        case .outsideAllowedContainer(let target):
            return "目标路径不在允许的应用或残留目录范围内：\(target)"
        case .containsGitRepository(let path):
            return "检测到 Git 仓库（.git），禁止清理：\(path)"
        case .targetEqualsSharedContainer(let path):
            return "禁止直接删除共享根容器目录：\(path)"
        case .doesNotExist(let path):
            return "目标路径不存在：\(path)"
        }
    }
}

public struct AppUninstallerSafetyGuard: Sendable {
    public let homeDirectory: URL
    public let applicationsDirectory: URL
    public let userApplicationsDirectory: URL
    public let globalLaunchAgentsDirectory: URL
    public let selfBundleURL: URL?

    public static let protectedBundleIDs: Set<String> = [
        "com.local.diskguard",
        "com.tencent.xinwechat",
        "com.alibaba.dingtalkmac",
        "5zsl2cju2t.com.dingtalk.mac"
    ]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationsDirectory: URL = URL(fileURLWithPath: "/Applications"),
        userApplicationsDirectory: URL? = nil,
        globalLaunchAgentsDirectory: URL = URL(fileURLWithPath: "/Library/LaunchAgents"),
        selfBundleURL: URL? = Bundle.main.bundleURL
    ) {
        let stdHome = homeDirectory.standardizedFileURL
        self.homeDirectory = stdHome
        self.applicationsDirectory = applicationsDirectory.standardizedFileURL
        self.userApplicationsDirectory = (userApplicationsDirectory ?? stdHome.appendingPathComponent("Applications")).standardizedFileURL
        self.globalLaunchAgentsDirectory = globalLaunchAgentsDirectory.standardizedFileURL
        self.selfBundleURL = selfBundleURL?.standardizedFileURL
    }

    private var canonicalHome: URL {
        homeDirectory.resolvingSymlinksInPath().standardizedFileURL
    }

    private var sharedContainerRoots: Set<String> {
        let home = canonicalHome
        let raw = [
            home.path,
            applicationsDirectory.path,
            userApplicationsDirectory.path,
            globalLaunchAgentsDirectory.path,
            home.appendingPathComponent("Library").path,
            home.appendingPathComponent("Library/Application Support").path,
            home.appendingPathComponent("Library/Caches").path,
            home.appendingPathComponent("Library/Preferences").path,
            home.appendingPathComponent("Library/Containers").path,
            home.appendingPathComponent("Library/Group Containers").path,
            home.appendingPathComponent("Library/Logs").path,
            home.appendingPathComponent("Library/Saved Application State").path,
            home.appendingPathComponent("Library/WebKit").path,
            home.appendingPathComponent("Library/HTTPStorages").path,
            home.appendingPathComponent("Library/Cookies").path,
            home.appendingPathComponent("Library/LaunchAgents").path
        ]
        return Set(raw.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path })
    }

    private var allowedArtifactParents: [String] {
        let home = canonicalHome
        let raw = [
            applicationsDirectory.path,
            userApplicationsDirectory.path,
            globalLaunchAgentsDirectory.path,
            home.appendingPathComponent("Library/Application Support").path,
            home.appendingPathComponent("Library/Caches").path,
            home.appendingPathComponent("Library/Preferences").path,
            home.appendingPathComponent("Library/Containers").path,
            home.appendingPathComponent("Library/Group Containers").path,
            home.appendingPathComponent("Library/Logs").path,
            home.appendingPathComponent("Library/Saved Application State").path,
            home.appendingPathComponent("Library/WebKit").path,
            home.appendingPathComponent("Library/HTTPStorages").path,
            home.appendingPathComponent("Library/Cookies").path,
            home.appendingPathComponent("Library/LaunchAgents").path
        ]
        return raw.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path }
    }

    private var protectedExactPaths: Set<String> {
        let home = canonicalHome
        return Set([
            "/",
            "/System",
            "/Applications",
            "/usr",
            "/bin",
            "/sbin",
            "/etc",
            "/var",
            "/private/var",
            "/var/db",
            "/private/var/db",
            home.path
        ])
    }

    private var protectedSubtrees: [String] {
        let home = canonicalHome
        let rawPaths = [
            "/System",
            "/usr",
            "/bin",
            "/sbin",
            "/etc",
            "/private/etc",
            "/var/db",
            "/private/var/db",
            home.appendingPathComponent("Desktop").path,
            home.appendingPathComponent("Documents").path,
            home.appendingPathComponent("Pictures").path,
            home.appendingPathComponent("Movies").path,
            home.appendingPathComponent("Music").path,
            home.appendingPathComponent(".ssh").path,
            home.appendingPathComponent(".gnupg").path,
            home.appendingPathComponent("Library/Keychains").path,
            home.appendingPathComponent("Library/Containers/com.tencent.xinWeChat").path,
            home.appendingPathComponent("Library/Containers/5ZSL2CJU2T.com.dingtalk.mac").path
        ]
        return rawPaths.map {
            URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path
        }
    }

    public func appProtectionReason(bundleURL: URL, bundleIdentifier: String?) -> String? {
        let stdPath = bundleURL.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL.path
        if stdPath.hasPrefix("/System/") {
            return "macOS 系统受保护应用"
        }
        if let selfBundleURL {
            let selfPath = selfBundleURL.resolvingSymlinksInPath().standardizedFileURL.path
            if stdPath == selfPath {
                return "DiskGuard 本应用受保护"
            }
        }
        if let rawID = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines), !rawID.isEmpty {
            let lower = rawID.lowercased()
            if lower.hasPrefix("com.apple.") {
                return "Apple 系统组件"
            }
            if lower == "com.local.diskguard" {
                return "DiskGuard 本应用受保护"
            }
            if lower == "com.tencent.xinwechat" {
                return "微信聊天数据容器受安全红线保护"
            }
            if lower == "com.alibaba.dingtalkmac" || lower == "5zsl2cju2t.com.dingtalk.mac" {
                return "钉钉数据容器受安全红线保护"
            }
        }
        return nil
    }

    private static func lstatMode(atPath path: String) -> mode_t? {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            return nil
        }
        return st.st_mode & S_IFMT
    }

    @discardableResult
    public func validateArtifact(
        url: URL,
        forApp app: InstalledAppInfo
    ) throws -> URL {
        if let reason = app.protectionReason ?? appProtectionReason(bundleURL: app.bundleURL, bundleIdentifier: app.bundleIdentifier) {
            throw UninstallerGuardRejection.protectedApp(reason)
        }

        let standardizedTarget = url.standardizedFileURL
        guard let targetMode = Self.lstatMode(atPath: standardizedTarget.path) else {
            throw UninstallerGuardRejection.doesNotExist(standardizedTarget.path)
        }
        if targetMode == S_IFLNK {
            throw UninstallerGuardRejection.symbolicLinkRejected(standardizedTarget.path)
        }

        let canonicalTarget = standardizedTarget.resolvingSymlinksInPath().standardizedFileURL
        let targetPath = canonicalTarget.path

        if sharedContainerRoots.contains(targetPath) {
            throw UninstallerGuardRejection.targetEqualsSharedContainer(targetPath)
        }
        if protectedExactPaths.contains(targetPath) {
            throw UninstallerGuardRejection.protectedPath(targetPath)
        }
        for subtree in protectedSubtrees {
            if targetPath == subtree || targetPath.hasPrefix(subtree + "/") {
                throw UninstallerGuardRejection.protectedPath(targetPath)
            }
        }

        let parentPath = canonicalTarget.deletingLastPathComponent().path
        let inAllowedParent = allowedArtifactParents.contains { $0 == parentPath }
        guard inAllowedParent else {
            throw UninstallerGuardRejection.outsideAllowedContainer(target: targetPath)
        }

        if canonicalTarget.pathComponents.contains(".git") {
            throw UninstallerGuardRejection.containsGitRepository(targetPath)
        }
        if targetMode == S_IFDIR {
            let dotGit = canonicalTarget.appendingPathComponent(".git")
            if Self.lstatMode(atPath: dotGit.path) != nil {
                throw UninstallerGuardRejection.containsGitRepository(targetPath)
            }
        }

        return canonicalTarget
    }
}

public struct AppUninstallerScanner: Sendable {
    public let safetyGuard: AppUninstallerSafetyGuard

    private static let genericStopWords: Set<String> = [
        "app", "helper", "data", "cache", "caches", "apple", "google", "microsoft",
        "adobe", "system", "temp", "tmp", "test", "local", "default", "common",
        "shared", "cloud", "sync", "update", "updater", "install", "installer",
        "tools", "tool", "utils", "core", "client", "server", "desktop", "mac"
    ]

    public init(safetyGuard: AppUninstallerSafetyGuard = AppUninstallerSafetyGuard()) {
        self.safetyGuard = safetyGuard
    }

    public func scanInstalledApps(
        sizeCache: DirectorySizeCache? = nil,
        runningApps: [(bundleIdentifier: String?, bundleURL: URL?, pid: Int32)]? = nil
    ) -> (apps: [InstalledAppInfo], durationSeconds: TimeInterval) {
        let start = DispatchTime.now().uptimeNanoseconds
        let fm = FileManager.default

        let searchDirs = [safetyGuard.applicationsDirectory, safetyGuard.userApplicationsDirectory]
        var bundleURLs: [URL] = []
        var seenPaths: Set<String> = []

        for dir in searchDirs {
            guard let contents = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for entry in contents {
                guard entry.pathExtension.lowercased() == "app" else { continue }
                var st = stat()
                guard lstat(entry.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }
                let std = entry.standardizedFileURL
                if seenPaths.insert(std.path).inserted {
                    bundleURLs.append(std)
                }
            }
        }

        let runningSource: [(bundleIdentifier: String?, bundleURL: URL?, pid: Int32)]
        if let runningApps {
            runningSource = runningApps
        } else {
            runningSource = NSWorkspace.shared.runningApplications.map {
                ($0.bundleIdentifier, $0.bundleURL, $0.processIdentifier)
            }
        }

        var runningByBundlePath: [String: [Int32]] = [:]
        var runningByBundleID: [String: [Int32]] = [:]
        for proc in runningSource {
            if let bPath = proc.bundleURL?.standardizedFileURL.path {
                runningByBundlePath[bPath, default: []].append(proc.pid)
            }
            if let bID = proc.bundleIdentifier?.lowercased(), !bID.isEmpty {
                runningByBundleID[bID, default: []].append(proc.pid)
            }
        }

        let bundleURLsSnapshot = bundleURLs
        let pathPIDsMap = runningByBundlePath
        let idPIDsMap = runningByBundleID
        let resultsBox = OSAllocatedUnfairLock(initialState: [InstalledAppInfo]())

        DispatchQueue.concurrentPerform(iterations: bundleURLsSnapshot.count) { index in
            let appURL = bundleURLsSnapshot[index]
            let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist")
            let plistDict = (try? Data(contentsOf: infoPlistURL))
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }

            let bundleID = (plistDict?["CFBundleIdentifier"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (plistDict?["CFBundleDisplayName"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let bundleName = (plistDict?["CFBundleName"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let name = [displayName, bundleName]
                .compactMap { $0 }
                .first(where: { !$0.isEmpty }) ?? appURL.deletingPathExtension().lastPathComponent

            let shortVer = plistDict?["CFBundleShortVersionString"] as? String
            let bundleVer = plistDict?["CFBundleVersion"] as? String
            let version = (shortVer?.isEmpty == false) ? shortVer : bundleVer

            let size = FastDirectorySizer.directorySize(at: appURL, cache: sizeCache, cacheDepth: 1)
            let modDate = (try? appURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

            let pathPIDs = pathPIDsMap[appURL.path] ?? []
            let idPIDs = bundleID.flatMap { idPIDsMap[$0.lowercased()] } ?? []
            let pids = Array(Set(pathPIDs + idPIDs)).sorted()

            let protectionReason = safetyGuard.appProtectionReason(bundleURL: appURL, bundleIdentifier: bundleID)
            let info = InstalledAppInfo(
                name: name,
                bundleIdentifier: bundleID,
                version: version,
                bundleURL: appURL,
                bundleSizeBytes: size,
                lastModifiedDate: modDate,
                isRunning: !pids.isEmpty,
                runningPIDs: pids,
                isProtected: protectionReason != nil,
                protectionReason: protectionReason
            )

            resultsBox.withLock { $0.append(info) }
        }

        var results = resultsBox.withLock { $0 }

        results.sort { lhs, rhs in
            if lhs.bundleSizeBytes != rhs.bundleSizeBytes {
                return lhs.bundleSizeBytes > rhs.bundleSizeBytes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000.0
        return (results, elapsed)
    }

    public static func matchesArtifactName(
        candidateName: String,
        category: AppArtifactCategory,
        bundleIdentifier: String?,
        appName: String,
        otherInstalledBundleIDs: Set<String>
    ) -> Bool {
        let lowerCandidate = candidateName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowerCandidate.isEmpty else { return false }

        let stemCandidate: String = {
            if lowerCandidate.hasSuffix(".plist") {
                return String(lowerCandidate.dropLast(6))
            }
            if lowerCandidate.hasSuffix(".savedstate") {
                return String(lowerCandidate.dropLast(11))
            }
            if lowerCandidate.hasSuffix(".binarycookies") {
                return String(lowerCandidate.dropLast(14))
            }
            return lowerCandidate
        }()

        let normalizedAppBundleID = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for otherID in otherInstalledBundleIDs {
            let otherLower = otherID.lowercased()
            guard otherLower != normalizedAppBundleID else { continue }
            if stemCandidate == otherLower || lowerCandidate == otherLower {
                return false
            }
        }

        if let bid = normalizedAppBundleID, bid.count >= 5, bid.contains(".") {
            if stemCandidate == bid
                || stemCandidate.hasPrefix(bid + ".")
                || stemCandidate.hasPrefix(bid + "-") {
                return true
            }
            if (category == .containers || category == .groupContainers)
                && (stemCandidate.hasSuffix("." + bid) || stemCandidate.contains("." + bid + ".")) {
                return true
            }
        }

        let allowNameMatch: Bool
        switch category {
        case .applicationSupport, .caches, .logs:
            allowNameMatch = true
        case .appBundle, .preferences, .containers, .groupContainers, .savedState, .launchAgents:
            allowNameMatch = false
        }

        if allowNameMatch {
            let cleanAppName = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if cleanAppName.count >= 4,
               !genericStopWords.contains(cleanAppName),
               stemCandidate == cleanAppName {
                return true
            }
        }

        return false
    }

    public func scanArtifacts(
        for app: InstalledAppInfo,
        otherInstalledBundleIDs: Set<String>,
        sizeCache: DirectorySizeCache? = nil
    ) -> [AppRelatedArtifact] {
        let fm = FileManager.default
        let home = safetyGuard.homeDirectory

        var artifacts: [AppRelatedArtifact] = []
        let bundleProtectedReason = app.protectionReason
            ?? safetyGuard.appProtectionReason(bundleURL: app.bundleURL, bundleIdentifier: app.bundleIdentifier)
        let bundleNeedsAdmin = !fm.isWritableFile(atPath: app.bundleURL.deletingLastPathComponent().path)
            || !fm.isWritableFile(atPath: app.bundleURL.path)

        let bundleSize = FastDirectorySizer.directorySize(at: app.bundleURL, cache: sizeCache, cacheDepth: 1)
        artifacts.append(AppRelatedArtifact(
            url: app.bundleURL,
            displayName: app.bundleURL.lastPathComponent,
            category: .appBundle,
            sizeBytes: bundleSize,
            isSelectedByDefault: bundleProtectedReason == nil,
            requiresAdmin: bundleNeedsAdmin,
            isProtected: bundleProtectedReason != nil,
            protectionReason: bundleProtectedReason
        ))

        let scanLocations: [(directory: URL, category: AppArtifactCategory, needsAdmin: Bool)] = [
            (home.appendingPathComponent("Library/Application Support"), .applicationSupport, false),
            (home.appendingPathComponent("Library/Caches"), .caches, false),
            (home.appendingPathComponent("Library/Preferences"), .preferences, false),
            (home.appendingPathComponent("Library/Containers"), .containers, false),
            (home.appendingPathComponent("Library/Group Containers"), .groupContainers, false),
            (home.appendingPathComponent("Library/Logs"), .logs, false),
            (home.appendingPathComponent("Library/Saved Application State"), .savedState, false),
            (home.appendingPathComponent("Library/WebKit"), .savedState, false),
            (home.appendingPathComponent("Library/HTTPStorages"), .savedState, false),
            (home.appendingPathComponent("Library/Cookies"), .savedState, false),
            (home.appendingPathComponent("Library/LaunchAgents"), .launchAgents, false),
            (safetyGuard.globalLaunchAgentsDirectory, .launchAgents, true)
        ]

        var seenPaths = Set<String>([app.bundleURL.standardizedFileURL.path])

        for loc in scanLocations {
            guard let children = try? fm.contentsOfDirectory(
                at: loc.directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for child in children {
                var st = stat()
                guard lstat(child.path, &st) == 0 else { continue }
                let mode = st.st_mode & S_IFMT
                guard mode == S_IFDIR || mode == S_IFREG else { continue }

                let name = child.lastPathComponent
                if loc.category == .launchAgents && child.pathExtension.lowercased() != "plist" {
                    continue
                }

                guard Self.matchesArtifactName(
                    candidateName: name,
                    category: loc.category,
                    bundleIdentifier: app.bundleIdentifier,
                    appName: app.name,
                    otherInstalledBundleIDs: otherInstalledBundleIDs
                ) else {
                    continue
                }

                let stdChild = child.standardizedFileURL
                guard seenPaths.insert(stdChild.path).inserted else { continue }

                var protectionError: String?
                do {
                    _ = try safetyGuard.validateArtifact(url: stdChild, forApp: app)
                } catch {
                    protectionError = error.localizedDescription
                }

                let sizeBytes: Int64
                if mode == S_IFDIR {
                    sizeBytes = FastDirectorySizer.directorySize(at: stdChild, cache: sizeCache, cacheDepth: 1)
                } else {
                    let vals = try? stdChild.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
                    sizeBytes = Int64(vals?.totalFileAllocatedSize ?? vals?.fileAllocatedSize ?? 0)
                }

                var launchAgentLabel: String?
                if loc.category == .launchAgents,
                   let data = try? Data(contentsOf: stdChild),
                   let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    launchAgentLabel = plist["Label"] as? String
                }

                let writable = fm.isWritableFile(atPath: loc.directory.path) && fm.isWritableFile(atPath: stdChild.path)
                let requiresAdmin = loc.needsAdmin || !writable

                artifacts.append(AppRelatedArtifact(
                    url: stdChild,
                    displayName: name,
                    category: loc.category,
                    sizeBytes: sizeBytes,
                    isSelectedByDefault: protectionError == nil,
                    requiresAdmin: requiresAdmin,
                    launchAgentLabel: launchAgentLabel,
                    isProtected: protectionError != nil,
                    protectionReason: protectionError
                ))
            }
        }

        return artifacts
    }
}

public struct AppUninstallerController: Sendable {
    public let safetyGuard: AppUninstallerSafetyGuard
    public let commandRunner: any CommandExecution
    public let uid: uid_t

    public init(
        safetyGuard: AppUninstallerSafetyGuard = AppUninstallerSafetyGuard(),
        commandRunner: any CommandExecution = ProcessCommandRunner(),
        uid: uid_t = getuid()
    ) {
        self.safetyGuard = safetyGuard
        self.commandRunner = commandRunner
        self.uid = uid
    }

    public func uninstall(
        app: InstalledAppInfo,
        selectedArtifacts: [AppRelatedArtifact],
        quitIfRunning: Bool = true,
        terminateRunningAppHandler: (@Sendable ([Int32]) -> Void)? = nil,
        trashHandler: (URL) throws -> URL? = { url in
            var resultingURL: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
            return resultingURL as URL?
        }
    ) -> AppUninstallReport {
        var logs: [LogEntry] = []

        if let reason = app.protectionReason ?? safetyGuard.appProtectionReason(bundleURL: app.bundleURL, bundleIdentifier: app.bundleIdentifier) {
            logs.append(LogEntry(level: .error, message: "拒绝卸载受保护应用「\(app.name)」：\(reason)"))
            return AppUninstallReport(appName: app.name, trashedCount: 0, skippedCount: selectedArtifacts.count, reclaimedBytes: 0, messages: logs)
        }

        if quitIfRunning && app.isRunning && !app.runningPIDs.isEmpty {
            if let terminateRunningAppHandler {
                terminateRunningAppHandler(app.runningPIDs)
            } else {
                for pid in app.runningPIDs {
                    if let runningApp = NSRunningApplication(processIdentifier: pid) {
                        _ = runningApp.terminate()
                    }
                }
                let deadline = Date().addingTimeInterval(1.5)
                while Date() < deadline {
                    let stillAlive = app.runningPIDs.contains { NSRunningApplication(processIdentifier: $0) != nil }
                    if !stillAlive { break }
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
        }

        // Unload selected LaunchAgents before trashing their plists.
        for artifact in selectedArtifacts where artifact.category == .launchAgents && !artifact.isProtected {
            if let label = artifact.launchAgentLabel, !label.isEmpty {
                let target = StartupCommandBuilder.userDomainTarget(uid: uid, label: label)
                _ = commandRunner.run(executable: "/bin/launchctl", arguments: ["bootout", target], timeoutSeconds: 4.0)
                let domain = StartupCommandBuilder.guiDomain(uid: uid)
                _ = commandRunner.run(executable: "/bin/launchctl", arguments: ["bootout", domain, artifact.url.path], timeoutSeconds: 4.0)
            }
        }

        var trashedCount = 0
        var skippedCount = 0
        var reclaimedBytes: Int64 = 0
        var adminQueue: [(url: URL, artifact: AppRelatedArtifact)] = []

        for artifact in selectedArtifacts {
            if artifact.isProtected {
                skippedCount += 1
                logs.append(LogEntry(level: .warning, message: "已跳过受保护项目「\(artifact.displayName)」：\(artifact.protectionReason ?? "受保护")"))
                continue
            }

            do {
                let validURL = try safetyGuard.validateArtifact(url: artifact.url, forApp: app)
                if artifact.requiresAdmin {
                    adminQueue.append((validURL, artifact))
                    continue
                }
                _ = try trashHandler(validURL)
                trashedCount += 1
                reclaimedBytes += artifact.sizeBytes
                logs.append(LogEntry(
                    level: .success,
                    message: "已移入废纸篓：\(DiskByteFormatter.compactPath(validURL, home: safetyGuard.homeDirectory))（\(DiskByteFormatter.string(from: artifact.sizeBytes))）"
                ))
            } catch let rejection as UninstallerGuardRejection {
                skippedCount += 1
                logs.append(LogEntry(level: .warning, message: "安全拦截「\(artifact.displayName)」：\(rejection.description)"))
            } catch {
                // Fallback to admin move only when permission denied on valid artifact
                let nsError = error as NSError
                if nsError.domain == NSCocoaErrorDomain && (nsError.code == NSFileWriteNoPermissionError || nsError.code == 513),
                   let validURL = try? safetyGuard.validateArtifact(url: artifact.url, forApp: app) {
                    adminQueue.append((validURL, artifact))
                } else {
                    skippedCount += 1
                    logs.append(LogEntry(level: .warning, message: "未能移除「\(artifact.displayName)」：\(error.localizedDescription)"))
                }
            }
        }

        var cancelledByAdmin = false
        if !adminQueue.isEmpty {
            let trashDir = safetyGuard.homeDirectory.appendingPathComponent(".Trash").standardizedFileURL
            let commands: [String] = adminQueue.compactMap { item in
                let dest = StartupSafetyGuard.uniqueTrashDestination(
                    for: item.url.lastPathComponent,
                    in: trashDir
                )
                return "/bin/mv -f \(StartupSafetyGuard.singleQuoteShellArg(item.url.path)) \(StartupSafetyGuard.singleQuoteShellArg(dest.path))"
            }

            if !commands.isEmpty {
                let fullShell = commands.joined(separator: " && ")
                let script = StartupCommandBuilder.appleScriptForAdminShellCommand(fullShell)
                let res = commandRunner.run(
                    executable: "/usr/bin/osascript",
                    arguments: ["-e", script],
                    timeoutSeconds: 120.0
                )
                if res.exitCode == 0 && !res.timedOut {
                    for item in adminQueue {
                        trashedCount += 1
                        reclaimedBytes += item.artifact.sizeBytes
                        logs.append(LogEntry(
                            level: .success,
                            message: "已授权移入废纸篓：\(DiskByteFormatter.compactPath(item.url, home: safetyGuard.homeDirectory))（\(DiskByteFormatter.string(from: item.artifact.sizeBytes))）"
                        ))
                    }
                } else if StartupItemController.isCancellationOutput(res.stderr) {
                    cancelledByAdmin = true
                    skippedCount += adminQueue.count
                    logs.append(LogEntry(level: .info, message: "已取消需要管理员权限的卸载项授权。"))
                } else {
                    skippedCount += adminQueue.count
                    let detail = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    logs.append(LogEntry(level: .error, message: "管理员授权移入废纸篓失败：\(detail.isEmpty ? "exit \(res.exitCode)" : detail)"))
                }
            }
        }

        return AppUninstallReport(
            appName: app.name,
            trashedCount: trashedCount,
            skippedCount: skippedCount,
            reclaimedBytes: reclaimedBytes,
            messages: logs,
            cancelledByAdmin: cancelledByAdmin
        )
    }
}
