import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import DiskGuardCore

public enum FilterTab: String, CaseIterable, Identifiable {
    case all
    case safe
    case caution
    case readOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .safe: return "安全缓存"
        case .caution: return "需确认"
        case .readOnly: return "空间洞察"
        }
    }

    public var tier: RiskTier? {
        switch self {
        case .all: return nil
        case .safe: return .safe
        case .caution: return .caution
        case .readOnly: return .readOnly
        }
    }
}

public enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(SemVer)
    case available(ReleaseInfo)
    case downloading(ReleaseInfo, String)
    case failed(String)
}

public enum PendingProcessAction: Identifiable {
    case forceGroup(ProcessGroup)
    case gracefulCLIGroup(ProcessGroup)
    case forceProcess(ProcessEntry)

    public var id: String {
        switch self {
        case .forceGroup(let group):
            return "group.force.\(group.id)"
        case .gracefulCLIGroup(let group):
            return "group.graceful.\(group.id)"
        case .forceProcess(let proc):
            return "proc.\(proc.pid)"
        }
    }

    public var confirmButtonTitle: String {
        switch self {
        case .forceGroup, .forceProcess:
            return "强制结束"
        case .gracefulCLIGroup:
            return "确认全部退出"
        }
    }

    public var isDestructive: Bool {
        switch self {
        case .forceGroup, .forceProcess:
            return true
        case .gracefulCLIGroup:
            return false
        }
    }

    public var title: String {
        switch self {
        case .forceGroup(let group):
            return group.processCount > 1
                ? "强制结束「\(group.displayName)」全部 \(group.processCount) 个进程？"
                : "强制结束「\(group.displayName)」？"
        case .gracefulCLIGroup(let group):
            return "退出全部 \(group.processCount) 个「\(group.displayName)」命令行进程？"
        case .forceProcess(let proc):
            return "强制结束进程「\(proc.name)」(PID \(proc.pid))？"
        }
    }

    public var message: String {
        switch self {
        case .forceGroup(let group):
            return "将向「\(group.displayName)」的 \(group.processCount) 个进程发送强制终止信号（SIGKILL），未保存的更改可能会丢失。"
        case .gracefulCLIGroup(let group):
            return "「\(group.displayName)」是命令行进程组，可能包含终端、编辑器或其他后台服务正在使用的实例。点击「确认全部退出」将向全部 \(group.processCount) 个进程发送退出信号（SIGTERM）；如只需关闭单个实例，建议取消后展开子进程逐个结束。"
        case .forceProcess(let proc):
            return "将向进程 \(proc.name)（PID \(proc.pid)）发送强制终止信号（SIGKILL），未保存的更改可能会丢失。"
        }
    }
}

public enum StartupFilterTab: String, CaseIterable, Identifiable {
    case all
    case running
    case orphans
    case loginItems

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .running: return "正在运行"
        case .orphans: return "卸载残余"
        case .loginItems: return "应用登录项"
        }
    }
}

public enum PendingStartupAction: Identifiable {
    case toggleAdmin(item: StartupItem, enable: Bool)
    case trashPlist(item: StartupItem, requiresAdmin: Bool)
    case removeLoginItem(item: StartupItem)

    public var id: String {
        switch self {
        case .toggleAdmin(let item, let enable):
            return "startup.toggle.\(item.id).\(enable)"
        case .trashPlist(let item, _):
            return "startup.trash.\(item.id)"
        case .removeLoginItem(let item):
            return "startup.login.\(item.id)"
        }
    }

    public var confirmButtonTitle: String {
        switch self {
        case .toggleAdmin(_, let enable):
            return enable ? "授权并启用" : "授权并禁用"
        case .trashPlist(_, let requiresAdmin):
            return requiresAdmin ? "授权并移入废纸篓" : "移入废纸篓"
        case .removeLoginItem:
            return "从登录项移除"
        }
    }

    public var isDestructive: Bool {
        switch self {
        case .toggleAdmin(_, let enable):
            return !enable
        case .trashPlist, .removeLoginItem:
            return true
        }
    }

    public var title: String {
        switch self {
        case .toggleAdmin(let item, let enable):
            return enable
                ? "授权启用系统级启动项「\(item.displayName)」？"
                : "授权禁用系统级启动项「\(item.displayName)」？"
        case .trashPlist(let item, _):
            return "将启动项配置「\(item.displayName)」移入废纸篓？"
        case .removeLoginItem(let item):
            return "从「登录时打开」移除「\(item.displayName)」？"
        }
    }

    public var message: String {
        switch self {
        case .toggleAdmin(let item, let enable):
            let action = enable ? "启用并加载" : "禁用并停止"
            let pidNote = item.runtime.pid.map { "当前正在运行（PID \($0)）。" } ?? "当前未运行。"
            return "即将通过 macOS 管理员授权（密码或 Touch ID）\(action)系统级后台服务。\n\nLabel：\(item.label)\n路径：\(item.displayPath)\n状态：\(pidNote)\(enable ? "" : "\n\n配置文件会完整保留，你随时可以重新打开开关恢复。")"
        case .trashPlist(let item, let requiresAdmin):
            let pidNote = item.runtime.pid.map { "若正在运行（PID \($0)）将先停止服务，" } ?? ""
            let adminNote = requiresAdmin ? "需要弹出 macOS 管理员授权（密码或 Touch ID）。" : "可在当前用户权限下直接完成。"
            return "\(pidNote)随后将启动配置文件安全移入废纸篓（可在访达恢复），\(adminNote)\n\nLabel：\(item.label)\n路径：\(item.displayPath)"
        case .removeLoginItem(let item):
            return "将从 macOS「登录时打开」列表移除「\(item.displayName)」，不会删除应用程序本体（\(item.displayPath)）。"
        }
    }
}

public struct PendingUninstallRequest: Identifiable, Sendable {
    public let id = UUID()
    public let app: InstalledAppInfo
    public let artifacts: [AppRelatedArtifact]

    public var totalBytes: Int64 {
        artifacts.reduce(0) { $0 + $1.sizeBytes }
    }

    public var requiresAdmin: Bool {
        artifacts.contains(where: \.requiresAdmin)
    }
}

public struct MonitorTelemetry: Sendable, Equatable {
    public var snapshot: SystemSnapshot
    public var cpuHistory: [Double] = []
    public var memoryHistory: [Double] = []
    public var networkDownHistory: [Double] = []
}

@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var volumeStats: VolumeStats = DiskScanner.readVolumeStats()
    @Published public var fdaStatus: FDAStatus = .granted
    @Published public var items: [ScanItem] = []
    @Published public var selectedIDs: Set<String> = []
    @Published public var activeFilter: FilterTab = .all {
        didSet {
            guard !isInitializing else { return }
            preferences.activeFilterRawValue = activeFilter.rawValue
        }
    }
    @Published public var searchText: String = ""
    @Published public var isScanning: Bool = false
    @Published public var scanProgressText: String = "准备就绪"
    @Published public var scanDuration: TimeInterval?
    @Published public var isCleaning: Bool = false
    @Published public var cleanProgress: Double = 0
    @Published public var logs: [LogEntry] = []
    @Published public var isLogDrawerExpanded: Bool = false {
        didSet {
            guard !isInitializing else { return }
            preferences.isLogDrawerExpanded = isLogDrawerExpanded
        }
    }
    @Published public var appearanceMode: AppearanceMode = .system {
        didSet {
            guard !isInitializing else { return }
            preferences.appearanceMode = appearanceMode
            applyAppAppearance()
        }
    }
    @Published public var pendingCleanItems: [ScanItem]?
    @Published public var activeBrowser: BrowserContext?
    @Published public var updateState: UpdateState = .idle
    @Published public var showingUpdateSheet: Bool = false
    @Published public var activeSection: MainSectionTab = .storage {
        didSet {
            guard !isInitializing else { return }
            preferences.activeMainSectionRawValue = activeSection.rawValue
        }
    }
    @Published public var telemetry: MonitorTelemetry
    public var systemSnapshot: SystemSnapshot { telemetry.snapshot }
    public var cpuHistory: [Double] { telemetry.cpuHistory }
    public var memoryHistory: [Double] { telemetry.memoryHistory }
    public var networkDownHistory: [Double] { telemetry.networkDownHistory }
    @Published public var processSearchText: String = ""
    @Published public var onlyClosableProcesses: Bool = false
    @Published public var pendingProcessTermination: PendingProcessAction?
    @Published public var isMainWindowMinimized: Bool = false
    @Published public var hudDismissedForCurrentMinimize: Bool = false
    @Published public var floatingHUDOnMinimize: Bool = true {
        didSet {
            guard !isInitializing else { return }
            preferences.floatingHUDOnMinimize = floatingHUDOnMinimize
        }
    }
    @Published public var floatingHUDAlwaysOn: Bool = false {
        didSet {
            guard !isInitializing else { return }
            preferences.floatingHUDAlwaysOn = floatingHUDAlwaysOn
        }
    }
    @Published public var floatingHUDStyle: FloatingHUDStyle = .transparent {
        didSet {
            guard !isInitializing else { return }
            preferences.floatingHUDStyle = floatingHUDStyle
        }
    }
    @Published public var floatingHUDCollapsed: Bool = false {
        didSet {
            guard !isInitializing else { return }
            preferences.floatingHUDCollapsed = floatingHUDCollapsed
        }
    }
    @Published public var floatingHUDMode: FloatingHUDMode = .pet {
        didSet {
            guard !isInitializing else { return }
            preferences.floatingHUDMode = floatingHUDMode
            let collapsed = (floatingHUDMode == .pill)
            if floatingHUDCollapsed != collapsed {
                floatingHUDCollapsed = collapsed
            }
        }
    }
    @Published public var activePetID: String = PetPack.builtInWestieID {
        didSet {
            guard !isInitializing else { return }
            preferences.activePetID = activePetID
        }
    }
    @Published public var petDisplaySize: PetDisplaySize = .medium {
        didSet {
            guard !isInitializing else { return }
            preferences.petDisplaySize = petDisplaySize
        }
    }
    @Published public var showingPetManagerSheet: Bool = false
    @Published public var currentPetMood: PetMood = .idle
    @Published public var petBubbleText: String?
    public let petAssetStore = PetAssetStore()
    @Published public var showMenuBarExtra: Bool = true {
        didSet {
            guard !isInitializing, showMenuBarExtra != oldValue else { return }
            preferences.showMenuBarExtra = showMenuBarExtra
        }
    }
    @Published public var showMenuBarMetrics: Bool = true {
        didSet {
            guard !isInitializing, showMenuBarMetrics != oldValue else { return }
            preferences.showMenuBarMetrics = showMenuBarMetrics
        }
    }
    @Published public var menuBarMetrics: Set<MenuBarMetric> = Set(MenuBarMetric.defaultSelection) {
        didSet {
            guard !isInitializing, menuBarMetrics != oldValue else { return }
            preferences.menuBarMetrics = menuBarMetrics
        }
    }
    @Published public var keepAwakeMode: KeepAwakeMode = .systemAndDisplay {
        didSet {
            guard !isInitializing, keepAwakeMode != oldValue else { return }
            preferences.keepAwakeMode = keepAwakeMode
        }
    }
    @Published public var keepAwakePreventLidSleep: Bool = true {
        didSet {
            guard !isInitializing, keepAwakePreventLidSleep != oldValue else { return }
            preferences.keepAwakePreventLidSleep = keepAwakePreventLidSleep
        }
    }
    @Published public var keepAwakeDefaultDuration: KeepAwakeDuration = .indefinite {
        didSet {
            guard !isInitializing, keepAwakeDefaultDuration != oldValue else { return }
            preferences.keepAwakeDefaultDuration = keepAwakeDefaultDuration
        }
    }
    @Published public var keepAwakeLowBatteryProtection: Bool = true {
        didSet {
            guard !isInitializing, keepAwakeLowBatteryProtection != oldValue else { return }
            preferences.keepAwakeLowBatteryProtection = keepAwakeLowBatteryProtection
        }
    }
    @Published public var keepAwakeState: KeepAwakeState = .inactive
    @Published public var lidSleepStatus: LidSleepStatus = .default
    @Published public var isUpdatingLidSleep: Bool = false
    @Published public var lidSleepLastError: String?
    @Published public var launchAtLogin: Bool = false
    @Published public var startupItems: [StartupItem] = []
    @Published public var isScanningStartup: Bool = false
    @Published public var startupScanDuration: TimeInterval?
    @Published public var loginItemsAccess: LoginItemsAccessStatus = .available
    @Published public var startupFilter: StartupFilterTab = .all
    @Published public var startupSearchText: String = ""
    @Published public var collapsedStartupGroups: Set<StartupGroupCategory> = []
    @Published public var pendingStartupAction: PendingStartupAction?
    @Published public var mutatingStartupItemIDs: Set<String> = []
    @Published public var installedApps: [InstalledAppInfo] = []
    @Published public var isScanningApps: Bool = false
    @Published public var appScanDuration: TimeInterval?
    @Published public var appSearchText: String = ""
    @Published public var appSortOrder: AppSortOrder = .sizeDesc
    @Published public var selectedUninstallAppID: String?
    @Published public var selectedArtifactIDs: Set<String> = []
    @Published public var isScanningAppArtifacts: Bool = false
    @Published public var isUninstallingApp: Bool = false
    @Published public var pendingUninstallRequest: PendingUninstallRequest?
    @Published public var listeningPorts: [ListeningPortEntry] = []
    @Published public var isScanningPorts: Bool = false
    @Published public var portScanDuration: TimeInterval?
    @Published public var portFilter: PortFilterTab = .all
    @Published public var portSearchText: String = ""
    @Published public var collapsedTiers: Set<RiskTier> = [] {
        didSet {
            guard !isInitializing else { return }
            preferences.collapsedTiers = collapsedTiers
        }
    }

    public let sizeCache = DirectorySizeCache()
    public let currentVersion: SemVer = AppUpdater.currentAppVersion()
    public let currentBuildNumber: String = AppUpdater.currentBuildNumber()

    private let preferences: UserPreferences
    private let systemSampler: SystemMonitorSampler
    private let keepAwakeController = KeepAwakeController()
    private let lidSleepController = LidSleepController()
    private var lowBatteryGuardArmed = true
    private var lidSleepTask: Task<Void, Never>?
    private var isInitializing = true
    private var scanTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var startupScanTask: Task<Void, Never>?
    private var startupScanGeneration: UInt64 = 0
    private var appScanTask: Task<Void, Never>?
    private var appScanGeneration: UInt64 = 0
    private var artifactScanTask: Task<Void, Never>?
    private var artifactScanGeneration: UInt64 = 0
    private var portScanTask: Task<Void, Never>?
    private var portScanGeneration: UInt64 = 0
    private var hasAutoCheckedUpdate = false
    private var scanGeneration: UInt64 = 0
    private var streamedByID: [String: ScanItem] = [:]
    private var lastStreamPublish: ContinuousClock.Instant?
    private var petMoodStabilizer = PetMoodStabilizer()
    private var petHappyBoostUntil: Date?
    private var petBubbleDismissTask: Task<Void, Never>?

    public init(preferences: UserPreferences = UserPreferences()) {
        let sampler = SystemMonitorSampler()
        self.systemSampler = sampler
        self.telemetry = MonitorTelemetry(snapshot: sampler.sample(includeTopProcesses: false))
        self.preferences = preferences
        self.appearanceMode = preferences.appearanceMode
        self.collapsedTiers = preferences.collapsedTiers
        self.activeFilter = FilterTab(rawValue: preferences.activeFilterRawValue) ?? .all
        self.isLogDrawerExpanded = preferences.isLogDrawerExpanded
        self.floatingHUDOnMinimize = preferences.floatingHUDOnMinimize
        self.floatingHUDAlwaysOn = preferences.floatingHUDAlwaysOn
        self.floatingHUDStyle = preferences.floatingHUDStyle
        self.floatingHUDCollapsed = preferences.floatingHUDCollapsed
        self.floatingHUDMode = preferences.floatingHUDMode
        self.activePetID = preferences.activePetID
        self.petDisplaySize = preferences.petDisplaySize
        self.showMenuBarExtra = preferences.showMenuBarExtra
        self.showMenuBarMetrics = preferences.showMenuBarMetrics
        self.menuBarMetrics = preferences.menuBarMetrics
        let savedKeepAwakeMode = preferences.keepAwakeMode
        self.keepAwakeMode = savedKeepAwakeMode
        self.keepAwakePreventLidSleep = preferences.keepAwakePreventLidSleep
        self.keepAwakeDefaultDuration = preferences.keepAwakeDefaultDuration
        self.keepAwakeLowBatteryProtection = preferences.keepAwakeLowBatteryProtection
        self.keepAwakeState = KeepAwakeState(isActive: false, mode: savedKeepAwakeMode)
        self.lidSleepStatus = LidSleepStatus(
            isSleepDisabled: false,
            isPasswordlessAuthorized: preferences.lidSleepPasswordlessAuthorized,
            managedByDiskGuard: false
        )
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        self.activeSection = MainSectionTab(rawValue: preferences.activeMainSectionRawValue) ?? .storage
        self.isInitializing = false
        applyAppAppearance()
        refreshPetMood(now: Date())
    }

    public func applyAppAppearance() {
        switch appearanceMode {
        case .system:
            NSApp?.appearance = nil
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    public var selectedItems: [ScanItem] {
        items.filter { selectedIDs.contains($0.id) && $0.isSelectable }
    }

    public var selectedBytes: Int64 {
        selectedItems.reduce(0) { $0 + $1.sizeBytes }
    }

    public var trashBytes: Int64 {
        items.first(where: { $0.id == "tier3.trash" })?.sizeBytes ?? 0
    }

    public var projectedAvailableBytes: Int64 {
        volumeStats.importantAvailableBytes + selectedBytes
    }

    public func items(for tier: RiskTier) -> [ScanItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            guard item.tier == tier else { return false }
            if query.isEmpty { return true }
            return item.title.localizedCaseInsensitiveContains(query)
                || item.subtitle.localizedCaseInsensitiveContains(query)
                || item.displayPathURL.path.localizedCaseInsensitiveContains(query)
        }
    }

    public func count(for tab: FilterTab) -> Int {
        guard let tier = tab.tier else { return items.count }
        return items.filter { $0.tier == tier }.count
    }

    public func totalBytes(for tier: RiskTier) -> Int64 {
        items(for: tier).reduce(0) { $0 + $1.sizeBytes }
    }

    public var maxVisibleSizeBytes: Int64 {
        let visibleTiers: [RiskTier] = activeFilter.tier.map { [$0] } ?? RiskTier.allCases
        let visible = visibleTiers.flatMap { items(for: $0) }
        return max(1, visible.map(\.sizeBytes).max() ?? 1)
    }

    public func startScan() {
        scanTask?.cancel()
        refreshTask?.cancel()
        scanGeneration &+= 1
        let generation = scanGeneration

        sizeCache.clear()
        streamedByID.removeAll()
        lastStreamPublish = nil
        isScanning = true
        scanProgressText = "正在启动扫描..."

        let cache = sizeCache
        scanTask = Task {
            let scanner = DiskScanner()
            let result = await scanner.scanAll(
                sizeCache: cache,
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.scanGeneration == generation, self.isScanning else { return }
                        self.scanProgressText = progress
                    }
                },
                onBatch: { [weak self] batch in
                    Task { @MainActor [weak self] in
                        self?.mergeStreamedBatch(batch, generation: generation)
                    }
                }
            )
            if Task.isCancelled { return }
            guard self.scanGeneration == generation else { return }

            self.volumeStats = result.volumeStats
            self.fdaStatus = result.fdaStatus
            self.items = result.items
            self.scanDuration = result.durationSeconds
            self.isScanning = false
            self.scanProgressText = String(format: "扫描完成 (%.1f 秒)", result.durationSeconds)

            let validSelectableIDs = Set(result.items.filter(\.isSelectable).map(\.id))
            self.selectedIDs = self.selectedIDs.intersection(validSelectableIDs)

            self.appendLog(
                level: .info,
                message: String(format: "扫描完成（%.1f 秒），共发现 %d 个项目。", result.durationSeconds, result.items.count)
            )
        }
    }

    private func mergeStreamedBatch(_ batch: [ScanItem], generation: UInt64) {
        guard scanGeneration == generation, isScanning, !batch.isEmpty else { return }
        let wasEmpty = streamedByID.isEmpty
        for item in batch {
            streamedByID[item.id] = item
        }
        let now = ContinuousClock.now
        let shouldPublish = wasEmpty || lastStreamPublish.map { now - $0 >= .milliseconds(100) } ?? true
        if shouldPublish {
            lastStreamPublish = now
            self.items = DiskScanner.deduplicateAndSort(Array(streamedByID.values))
        }
    }

    public func selectAllSafe() {
        var added = 0
        var skippedRunning = 0
        for item in items where item.tier == .safe && item.isSelectable {
            if item.runningAppWarning == nil {
                if selectedIDs.insert(item.id).inserted {
                    added += 1
                }
            } else {
                skippedRunning += 1
            }
        }
        if skippedRunning > 0 {
            appendLog(level: .info, message: "「全选安全项」已自动跳过 \(skippedRunning) 个正在运行中的应用缓存（可手动单独勾选）。")
        } else if added > 0 {
            appendLog(level: .info, message: "已选中全部 \(added) 项可安全重建缓存。")
        }
    }

    public func deselectAll() {
        selectedIDs.removeAll()
    }

    public func toggleSelection(id: String) {
        guard let item = items.first(where: { $0.id == id }), item.isSelectable else { return }
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    public func toggleSection(_ tier: RiskTier) {
        if collapsedTiers.contains(tier) {
            collapsedTiers.remove(tier)
        } else {
            collapsedTiers.insert(tier)
        }
    }

    public func requestCleanSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        pendingCleanItems = targets
    }

    public func requestCleanSingle(_ item: ScanItem) {
        guard item.isSelectable else { return }
        pendingCleanItems = [item]
    }

    public func cancelPendingClean() {
        pendingCleanItems = nil
    }

    public func executePendingClean() {
        guard let targets = pendingCleanItems, !targets.isEmpty else { return }
        pendingCleanItems = nil
        isCleaning = true
        cleanProgress = 0
        isLogDrawerExpanded = true

        appendLog(level: .info, message: "开始安全清理（共 \(targets.count) 项，全部仅移入废纸篓）...")

        let cache = sizeCache
        Task {
            let safety = SafetyGuard()
            let total = targets.count
            var totalReclaimed: Int64 = 0
            var totalTrashed = 0
            var totalSkipped = 0

            for (index, item) in targets.enumerated() {
                let report = await Task.detached(priority: .userInitiated) {
                    safety.trash(
                        item: item,
                        sizeEstimator: { url in
                            cache.size(for: url) ?? SafetyGuard.defaultSizeBytes(at: url)
                        }
                    )
                }.value

                totalReclaimed += report.reclaimedBytes
                totalTrashed += report.trashedCount
                totalSkipped += report.skippedCount

                for entry in report.messages {
                    self.logs.append(entry)
                }
                self.cleanProgress = Double(index + 1) / Double(total)
                if report.trashedCount > 0 {
                    self.selectedIDs.remove(item.id)
                }
            }

            self.isCleaning = false
            self.appendLog(
                level: .success,
                message: "清理完成：共将 \(totalTrashed) 项安全移入废纸篓（合计 \(DiskByteFormatter.string(from: totalReclaimed))，跳过 \(totalSkipped) 项）。请在访达「清倒废纸篓」后正式释放空间。"
            )
            if totalTrashed > 0 {
                self.triggerPetCleanCelebration(reclaimedBytes: totalReclaimed)
            }

            let affectedURLs = targets.flatMap(\.targets)
            await self.performIncrementalRefresh(affectedPaths: affectedURLs, includeTrash: true)
        }
    }

    public func revealInFinder(_ item: ScanItem) {
        let url = item.displayPathURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([item.allowedRoot])
        }
    }

    public func copyPath(_ item: ScanItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.displayPathURL.path, forType: .string)
        appendLog(level: .info, message: "已复制路径：\(item.displayPathURL.path)")
    }

    public func openTrashInApp() {
        activeBrowser = .trash
    }

    public func canBrowseInApp(_ item: ScanItem) -> Bool {
        if item.id == "tier3.trash" { return true }
        let path = item.displayPathURL.standardizedFileURL.path
        if path == "/" { return false }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        let vals = try? item.displayPathURL.resourceValues(forKeys: [.isSymbolicLinkKey])
        return vals?.isSymbolicLink != true
    }

    public func openFolderInApp(_ item: ScanItem) {
        if item.id == "tier3.trash" {
            activeBrowser = .trash
            return
        }
        guard canBrowseInApp(item) else {
            revealInFinder(item)
            return
        }
        activeBrowser = .folder(
            title: item.title,
            rootURL: item.displayPathURL,
            tier: item.tier,
            allowedRoot: item.allowedRoot,
            lockReason: item.lockReason
        )
    }

    public func appendLogs(_ entries: [LogEntry]) {
        guard !entries.isEmpty else { return }
        logs.append(contentsOf: entries)
        isLogDrawerExpanded = true
    }

    public func refreshAfterBrowserMutation(affectedPaths: [URL] = [], includeTrash: Bool = true) {
        refreshTask?.cancel()
        refreshTask = Task {
            await performIncrementalRefresh(affectedPaths: affectedPaths, includeTrash: includeTrash)
        }
    }

    private func performIncrementalRefresh(affectedPaths: [URL], includeTrash: Bool) async {
        guard !isScanning else { return }
        let scanner = DiskScanner()
        let refreshed = await scanner.refreshTargets(
            existingItems: items,
            affectedPaths: affectedPaths,
            includeTrash: includeTrash,
            fdaStatus: fdaStatus,
            sizeCache: sizeCache
        )
        if Task.isCancelled || isScanning { return }

        self.volumeStats = refreshed.volumeStats
        self.items = refreshed.items
        let validSelectableIDs = Set(refreshed.items.filter(\.isSelectable).map(\.id))
        self.selectedIDs = self.selectedIDs.intersection(validSelectableIDs)
        self.scanProgressText = "已增量更新（共 \(refreshed.items.count) 项）"
    }

    public func openTrashInFinder() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        NSWorkspace.shared.open(trashURL)
    }

    public func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - App Updates

    public func checkForUpdatesOnLaunchIfNeeded() {
        guard !hasAutoCheckedUpdate else { return }
        hasAutoCheckedUpdate = true
        checkForUpdates(silent: true)
    }

    public func handleVersionBadgeTap() {
        if case .available = updateState {
            showingUpdateSheet = true
        } else {
            checkForUpdates(silent: false)
        }
    }

    public func checkForUpdates(silent: Bool = false) {
        if case .downloading = updateState { return }
        updateTask?.cancel()
        if !silent {
            updateState = .checking
        }

        let current = currentVersion
        updateTask = Task {
            let updater = AppUpdater()
            do {
                let outcome = try await updater.checkForUpdates(currentVersion: current)
                if Task.isCancelled { return }
                switch outcome {
                case .updateAvailable(_, let release):
                    self.updateState = .available(release)
                    self.appendLog(level: .info, message: "发现 DiskGuard 新版本 \(release.tagName)（当前 \(current.displayTag)）。")
                    if !silent {
                        self.showingUpdateSheet = true
                    }
                case .upToDate(_, let latest):
                    self.updateState = .upToDate(latest)
                    if !silent {
                        self.appendLog(level: .info, message: "当前 \(current.displayTag) 已是最新版本（最新发布 \(latest.displayTag)）。")
                    }
                case .noReleasesYet:
                    self.updateState = .upToDate(current)
                    if !silent {
                        self.appendLog(level: .info, message: "仓库尚无正式发布的 Release（当前版本 \(current.displayTag)）。")
                    }
                }
            } catch {
                if Task.isCancelled { return }
                let msg = error.localizedDescription
                if silent {
                    self.updateState = .idle
                } else {
                    self.updateState = .failed(msg)
                    self.appendLog(level: .warning, message: "检查更新失败：\(msg)")
                    self.isLogDrawerExpanded = true
                }
            }
        }
    }

    public func performUpdate(_ release: ReleaseInfo) {
        if case .downloading = updateState { return }
        updateTask?.cancel()
        updateState = .downloading(release, "正在初始化更新...")

        updateTask = Task {
            let updater = AppUpdater()
            do {
                let prepared = try await updater.downloadAndPrepareUpdate(release: release) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if case .downloading = self.updateState {
                            self.updateState = .downloading(release, progress)
                        }
                    }
                }
                if Task.isCancelled { return }
                self.updateState = .downloading(release, "验证通过，正在替换并重启...")
                try updater.installAndRelaunch(prepared: prepared, targetAppURL: Bundle.main.bundleURL)
                self.appendLog(level: .success, message: "正在重启并升级至 \(release.tagName)...")
                self.showingUpdateSheet = false
                self.scanTask?.cancel()
                self.refreshTask?.cancel()
                self.stopSystemMonitoring()
                for window in NSApp.windows {
                    window.orderOut(nil)
                    window.close()
                }
                NSApp.terminate(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    exit(0)
                }
            } catch {
                if Task.isCancelled { return }
                let msg = error.localizedDescription
                self.updateState = .failed(msg)
                self.appendLog(level: .error, message: "更新失败：\(msg)")
                self.isLogDrawerExpanded = true
            }
        }
    }

    // MARK: - System Monitor & Floating HUD

    public var shouldShowFloatingHUD: Bool {
        floatingHUDAlwaysOn || (floatingHUDOnMinimize && isMainWindowMinimized && !hudDismissedForCurrentMinimize)
    }

    public func setMainWindowMinimized(_ minimized: Bool) {
        isMainWindowMinimized = minimized
        if !minimized {
            hudDismissedForCurrentMinimize = false
        }
    }

    public func toggleFloatingHUDPin() {
        floatingHUDAlwaysOn.toggle()
    }

    public func toggleFloatingHUDCollapsed() {
        let next: FloatingHUDMode = (floatingHUDMode == .expanded) ? .pill : .expanded
        setFloatingHUDMode(next)
    }

    public func setFloatingHUDMode(_ mode: FloatingHUDMode) {
        floatingHUDMode = mode
    }

    public var activePetPack: PetPack? {
        petAssetStore.pack(for: activePetID)
    }

    public func selectPet(id: String) {
        activePetID = id
        refreshPetMood(now: Date())
    }

    public var savedFloatingHUDOrigin: CGPoint? {
        preferences.floatingHUDOrigin
    }

    public func saveFloatingHUDOrigin(_ origin: CGPoint) {
        preferences.floatingHUDOrigin = origin
    }

    public func openPetManager() {
        showingPetManagerSheet = true
    }

    public func petInteractionTap() {
        let now = Date()
        petHappyBoostUntil = now.addingTimeInterval(4.0)
        refreshPetMood(now: now)

        let snap = telemetry.snapshot
        let memPct = Int((snap.memory.usedRatio * 100).rounded())
        let cpuPct = Int((snap.cpu.totalUsage * 100).rounded())
        let diskText = DiskByteFormatter.string(from: volumeStats.importantAvailableBytes)
        let name = activePetPack?.name ?? "西高地"
        let message = PetMoodEvaluator.bubbleMessage(
            for: currentPetMood,
            petName: name,
            memoryPercent: memPct,
            cpuPercent: cpuPct,
            diskAvailableText: diskText,
            reclaimedText: nil,
            triggeredByPetting: true
        )
        showPetBubble(message, durationSeconds: 2.8)
    }

    public func triggerPetCleanCelebration(reclaimedBytes: Int64) {
        let now = Date()
        petHappyBoostUntil = now.addingTimeInterval(6.0)
        refreshPetMood(now: now)

        let snap = telemetry.snapshot
        let memPct = Int((snap.memory.usedRatio * 100).rounded())
        let cpuPct = Int((snap.cpu.totalUsage * 100).rounded())
        let diskText = DiskByteFormatter.string(from: volumeStats.importantAvailableBytes)
        let name = activePetPack?.name ?? "西高地"
        let reclaimedText = reclaimedBytes > 0 ? DiskByteFormatter.string(from: reclaimedBytes) : nil
        let message = PetMoodEvaluator.bubbleMessage(
            for: .happy,
            petName: name,
            memoryPercent: memPct,
            cpuPercent: cpuPct,
            diskAvailableText: diskText,
            reclaimedText: reclaimedText,
            triggeredByPetting: false
        )
        showPetBubble(message, durationSeconds: 4.0)
    }

    private func showPetBubble(_ text: String, durationSeconds: TimeInterval) {
        petBubbleDismissTask?.cancel()
        petBubbleText = text
        petBubbleDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(durationSeconds * 1000)))
            guard !Task.isCancelled else { return }
            self?.petBubbleText = nil
        }
    }

    private func refreshPetMood(now: Date) {
        let snap = telemetry.snapshot
        let comps = Calendar.current.dateComponents([.hour, .minute], from: now)
        let isHappyBoost = petHappyBoostUntil.map { now < $0 } ?? false
        let input = PetMoodInput(
            cpuUsage: snap.cpu.totalUsage,
            memoryUsedRatio: snap.memory.usedRatio,
            memoryPressure: snap.memory.pressure,
            thermal: snap.health.thermal,
            diskAvailableBytes: volumeStats.importantAvailableBytes,
            batteryPercent: snap.health.battery?.currentPercent,
            batteryIsPluggedIn: snap.health.battery?.isPluggedIn ?? true,
            localHour: comps.hour ?? 12,
            localMinute: comps.minute ?? 0,
            isHappyBoostActive: isHappyBoost
        )
        let rawMood = PetMoodEvaluator.evaluateRaw(input: input)
        let nextMood = petMoodStabilizer.update(rawMood: rawMood, now: now)
        if currentPetMood != nextMood {
            currentPetMood = nextMood
        }
    }

    public func dismissFloatingHUD() {
        floatingHUDAlwaysOn = false
        if isMainWindowMinimized {
            hudDismissedForCurrentMinimize = true
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            syncSelfStartupItemState()
            appendLog(level: .info, message: launchAtLogin ? "已开启登录时自动启动。" : "已关闭登录时自动启动。")
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            syncSelfStartupItemState()
            appendLog(
                level: .warning,
                message: "无法修改登录自启设置（请确认 DiskGuard.app 位于 /Applications 目录并已正确打包）：\(error.localizedDescription)"
            )
            isLogDrawerExpanded = true
        }
    }

    private func syncSelfStartupItemState() {
        guard let idx = startupItems.firstIndex(where: { $0.kind == .appSelfLoginItem }) else { return }
        startupItems[idx] = startupItems[idx].updating(isEnabled: launchAtLogin)
    }

    // MARK: - Startup Items Management

    public var thirdPartyStartupCount: Int {
        startupItems.filter(\.isThirdParty).count
    }

    public var runningThirdPartyStartupCount: Int {
        startupItems.filter { $0.isThirdParty && $0.runtime.isRunning }.count
    }

    public var orphanStartupCount: Int {
        startupItems.filter { $0.isThirdParty && $0.isOrphan }.count
    }

    public var enabledStartupCount: Int {
        startupItems.filter { $0.isThirdParty && $0.isEnabled == true }.count
    }

    public func count(for filter: StartupFilterTab) -> Int {
        switch filter {
        case .all:
            return startupItems.filter { $0.groupCategory != .systemProtected }.count
        case .running:
            return startupItems.filter { $0.groupCategory != .systemProtected && $0.runtime.isRunning }.count
        case .orphans:
            return startupItems.filter { $0.groupCategory != .systemProtected && $0.isOrphan }.count
        case .loginItems:
            return startupItems.filter { $0.groupCategory == .loginItems }.count
        }
    }

    public var visibleStartupGroups: [StartupGroupCategory] {
        switch startupFilter {
        case .all, .running, .orphans:
            return [.userAgents, .globalServices, .loginItems]
        case .loginItems:
            return [.loginItems]
        }
    }

    public func filteredStartupItems(for group: StartupGroupCategory) -> [StartupItem] {
        guard group != .systemProtected else { return [] }
        let query = startupSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return startupItems.filter { item in
            guard item.groupCategory == group else { return false }

            switch startupFilter {
            case .all:
                break
            case .running:
                if !item.runtime.isRunning { return false }
            case .orphans:
                if !item.isOrphan { return false }
            case .loginItems:
                if item.groupCategory != .loginItems { return false }
            }

            guard !query.isEmpty else { return true }
            return item.displayName.localizedCaseInsensitiveContains(query)
                || item.label.localizedCaseInsensitiveContains(query)
                || item.displayPath.localizedCaseInsensitiveContains(query)
                || (item.executablePath?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    public func toggleStartupGroupCollapsed(_ group: StartupGroupCategory) {
        if collapsedStartupGroups.contains(group) {
            collapsedStartupGroups.remove(group)
        } else {
            collapsedStartupGroups.insert(group)
        }
    }

    public func refreshStartupItems(forceProcessSample: Bool = false) {
        startupScanTask?.cancel()
        startupScanGeneration &+= 1
        let generation = startupScanGeneration
        isScanningStartup = true

        let sampler = systemSampler
        let existingProcesses = systemSnapshot.processes
        let needSample = forceProcessSample || existingProcesses.isEmpty
        let selfEnabled = (SMAppService.mainApp.status == .enabled)
        self.launchAtLogin = selfEnabled

        startupScanTask = Task {
            let processes: [ProcessEntry]
            if needSample {
                let sampled = await DiskScanner.runOnIOQueue {
                    sampler.sample(includeTopProcesses: true, topLimit: 8)
                }
                processes = sampled.processes
            } else {
                processes = existingProcesses
            }

            if Task.isCancelled { return }

            let result = await DiskScanner.runOnIOQueue {
                let scanner = StartupItemScanner()
                return scanner.scanAll(
                    runningProcesses: processes,
                    selfLaunchAtLoginEnabled: selfEnabled,
                    includeLegacyLoginItems: true
                )
            }

            if Task.isCancelled || self.startupScanGeneration != generation { return }

            self.startupItems = result.items
            self.loginItemsAccess = result.loginItemsAccess
            self.startupScanDuration = result.durationSeconds
            self.isScanningStartup = false
            self.appendLog(
                level: .info,
                message: String(
                    format: "启动项扫描完成（%.2f 秒）：共 %d 项（%d 项正在后台运行，%d 项卸载残余）。",
                    result.durationSeconds,
                    self.thirdPartyStartupCount,
                    self.runningThirdPartyStartupCount,
                    self.orphanStartupCount
                )
            )
        }
    }

    public func toggleStartupItem(_ item: StartupItem, enable: Bool) {
        guard !item.isProtected else {
            appendLog(level: .warning, message: "「\(item.displayName)」属于受保护的必要启动项，禁止修改。")
            return
        }
        if item.kind == .appSelfLoginItem {
            setLaunchAtLogin(enable)
            return
        }
        guard item.canToggle else { return }
        if item.requiresAdminForToggle {
            pendingStartupAction = .toggleAdmin(item: item, enable: enable)
            return
        }
        executeToggleStartupItem(item, enable: enable)
    }

    public func requestTrashStartupItem(_ item: StartupItem) {
        guard !item.isProtected, item.canTrash else {
            appendLog(level: .warning, message: "「\(item.displayName)」受保护或不支持移入废纸篓。")
            return
        }
        pendingStartupAction = .trashPlist(item: item, requiresAdmin: item.requiresAdminForTrash)
    }

    public func requestRemoveLoginItem(_ item: StartupItem) {
        guard !item.isProtected, item.canRemoveLoginItem else { return }
        pendingStartupAction = .removeLoginItem(item: item)
    }

    public func cancelPendingStartupAction() {
        pendingStartupAction = nil
    }

    public func confirmPendingStartupAction() {
        guard let action = pendingStartupAction else { return }
        pendingStartupAction = nil
        switch action {
        case .toggleAdmin(let item, let enable):
            executeToggleStartupItem(item, enable: enable)
        case .trashPlist(let item, _):
            executeTrashStartupItem(item)
        case .removeLoginItem(let item):
            executeRemoveLoginItem(item)
        }
    }

    private func executeToggleStartupItem(_ item: StartupItem, enable: Bool) {
        mutatingStartupItemIDs.insert(item.id)
        Task {
            let outcome = await DiskScanner.runOnIOQueue {
                StartupItemController().setEnabled(enable, item: item)
            }
            self.mutatingStartupItemIDs.remove(item.id)
            self.handleStartupMutationOutcome(outcome)
        }
    }

    private func executeTrashStartupItem(_ item: StartupItem) {
        mutatingStartupItemIDs.insert(item.id)
        Task {
            let outcome = await DiskScanner.runOnIOQueue {
                StartupItemController().moveToTrash(item: item)
            }
            self.mutatingStartupItemIDs.remove(item.id)
            self.handleStartupMutationOutcome(outcome)
        }
    }

    private func executeRemoveLoginItem(_ item: StartupItem) {
        mutatingStartupItemIDs.insert(item.id)
        Task {
            let outcome = await DiskScanner.runOnIOQueue {
                StartupItemController().removeLegacyLoginItem(item: item)
            }
            self.mutatingStartupItemIDs.remove(item.id)
            self.handleStartupMutationOutcome(outcome)
        }
    }

    private func handleStartupMutationOutcome(_ outcome: StartupMutationOutcome) {
        switch outcome {
        case .succeeded(let message):
            appendLog(level: .success, message: message)
            refreshStartupItems(forceProcessSample: true)
        case .cancelled:
            appendLog(level: .info, message: "已取消启动项修改操作。")
        case .rejected(let reason):
            appendLog(level: .warning, message: reason)
            isLogDrawerExpanded = true
        case .failed(let message):
            appendLog(level: .error, message: message)
            isLogDrawerExpanded = true
        }
    }

    public func openLoginItemsSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openAutomationPrivacySettings() {
        if let url = URL(string: "x-apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    public func revealStartupItemInFinder(_ item: StartupItem) {
        guard let url = item.revealURL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.open(parent)
            }
        }
    }

    public func copyStartupItemPath(_ item: StartupItem) {
        let pathToCopy = item.plistURL?.path ?? item.executablePath ?? item.appBundlePath ?? item.label
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(pathToCopy, forType: .string)
        appendLog(level: .info, message: "已复制启动项路径：\(pathToCopy)")
    }

    public func openNetworkSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    public var memoryProcessGroups: [ProcessGroup] {
        filteredProcessGroups(sortedBy: .memory)
    }

    public var cpuProcessGroups: [ProcessGroup] {
        filteredProcessGroups(sortedBy: .cpu)
    }

    private func filteredProcessGroups(sortedBy metric: ProcessSortMetric) -> [ProcessGroup] {
        let pregrouped: [ProcessGroup]
        switch metric {
        case .memory:
            pregrouped = systemSnapshot.memoryGroups.isEmpty && !systemSnapshot.processes.isEmpty
                ? SystemMonitorSampler.groupProcesses(systemSnapshot.processes, sortBy: .memory)
                : systemSnapshot.memoryGroups
        case .cpu:
            pregrouped = systemSnapshot.cpuGroups.isEmpty && !systemSnapshot.processes.isEmpty
                ? SystemMonitorSampler.groupProcesses(systemSnapshot.processes, sortBy: .cpu)
                : systemSnapshot.cpuGroups
        }
        let query = processSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard onlyClosableProcesses || !query.isEmpty else {
            return pregrouped
        }
        return pregrouped.filter { group in
            if onlyClosableProcesses && group.isProtected {
                return false
            }
            if query.isEmpty { return true }
            if group.displayName.localizedCaseInsensitiveContains(query) {
                return true
            }
            return group.processes.contains { proc in
                proc.name.localizedCaseInsensitiveContains(query) || String(proc.pid).contains(query)
            }
        }
    }

    public func terminateGroup(_ group: ProcessGroup, mode: ProcessController.TerminateMode) {
        if mode == .force {
            pendingProcessTermination = .forceGroup(group)
            return
        }
        if group.appBundlePath == nil && group.processCount > 1 {
            pendingProcessTermination = .gracefulCLIGroup(group)
            return
        }
        executeTerminateGroup(group, mode: mode)
    }

    public func terminateProcess(_ process: ProcessEntry, mode: ProcessController.TerminateMode) {
        if mode == .force {
            pendingProcessTermination = .forceProcess(process)
            return
        }
        executeTerminateProcess(process, mode: mode)
    }

    public func cancelPendingProcessTermination() {
        pendingProcessTermination = nil
    }

    public func confirmPendingProcessTermination() {
        guard let action = pendingProcessTermination else { return }
        pendingProcessTermination = nil
        switch action {
        case .forceGroup(let group):
            executeTerminateGroup(group, mode: .force)
        case .gracefulCLIGroup(let group):
            executeTerminateGroup(group, mode: .graceful)
        case .forceProcess(let proc):
            executeTerminateProcess(proc, mode: .force)
        }
    }

    private func executeTerminateGroup(_ group: ProcessGroup, mode: ProcessController.TerminateMode) {
        Task {
            let report = await DiskScanner.runOnIOQueue {
                ProcessController.terminate(group: group, mode: mode)
            }
            if report.signaledCount > 0 {
                self.appendLog(
                    level: .success,
                    message: "已\(mode.actionLabel)「\(report.targetName)」共 \(report.signaledCount) 个进程。"
                )
            } else {
                self.appendLog(
                    level: .warning,
                    message: report.errorMessage ?? "未能\(mode.actionLabel)「\(report.targetName)」。"
                )
            }
            try? await Task.sleep(for: .milliseconds(450))
            await self.sampleSystemNow(includeProcesses: true)
        }
    }

    private func executeTerminateProcess(_ process: ProcessEntry, mode: ProcessController.TerminateMode) {
        Task {
            let report = await DiskScanner.runOnIOQueue {
                ProcessController.terminate(process: process, mode: mode)
            }
            if report.signaledCount > 0 {
                self.appendLog(
                    level: .success,
                    message: "已\(mode.actionLabel)进程「\(report.targetName)」(PID \(process.pid))。"
                )
            } else {
                self.appendLog(
                    level: .warning,
                    message: report.errorMessage ?? "未能\(mode.actionLabel)进程「\(report.targetName)」。"
                )
            }
            try? await Task.sleep(for: .milliseconds(450))
            await self.sampleSystemNow(includeProcesses: true)
            if self.activeSection == .ports || !self.listeningPorts.isEmpty {
                self.refreshListeningPorts()
            }
        }
    }

    public func startSystemMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            var tickCount = 0
            while !Task.isCancelled {
                guard let self else { return }
                let minimized = self.isMainWindowMinimized
                let onProcessTab = (self.activeSection == .memory || self.activeSection == .cpu)
                let needProcesses = !minimized && (onProcessTab || tickCount % 3 == 0)
                let refreshDisk = (tickCount > 0 && tickCount % 10 == 0 && !self.isScanning && !self.isCleaning)

                if self.keepAwakeState.isActive {
                    let refreshed = self.keepAwakeController.refreshIfExpired(now: Date())
                    if refreshed != self.keepAwakeState {
                        self.keepAwakeState = refreshed
                        if !refreshed.isActive {
                            if self.lidSleepStatus.isSleepDisabled && self.lidSleepStatus.managedByDiskGuard {
                                self.applyLidSleepDisabled(
                                    false,
                                    allowInteractiveAuth: false,
                                    reason: "定时防休眠已到期，已自动恢复空闲与合盖休眠。"
                                )
                            } else {
                                self.appendLog(level: .info, message: "定时防休眠已到期，已恢复系统默认休眠策略。")
                            }
                        }
                    }
                }

                await self.sampleSystemNow(includeProcesses: needProcesses)
                if Task.isCancelled { return }

                let currentBattery = self.systemSnapshot.health.battery
                if !self.lowBatteryGuardArmed && KeepAwakeSafetyEvaluator.shouldArmLowBatteryGuard(battery: currentBattery) {
                    self.lowBatteryGuardArmed = true
                }
                if KeepAwakeSafetyEvaluator.shouldAutoRestoreForLowBattery(
                    isKeepAwakeActive: self.keepAwakeState.isActive,
                    isLidSleepDisabled: self.lidSleepStatus.isSleepDisabled,
                    lidManagedByDiskGuard: self.lidSleepStatus.managedByDiskGuard,
                    protectionEnabled: self.keepAwakeLowBatteryProtection,
                    lowBatteryGuardArmed: self.lowBatteryGuardArmed,
                    battery: currentBattery
                ) {
                    let pct = currentBattery?.currentPercent ?? KeepAwakeSafetyEvaluator.defaultLowBatteryThresholdPercent
                    self.deactivateKeepAwake(
                        allowInteractiveAuth: false,
                        reason: "电量降至 \(pct)% 且未接电源，已自动关闭防休眠并恢复合盖休眠以保护电池。"
                    )
                }

                if (tickCount == 0 || tickCount % 15 == 0) && !self.isUpdatingLidSleep {
                    await self.syncSystemLidSleepState()
                    if Task.isCancelled { return }
                }

                if refreshDisk {
                    let stats = await DiskScanner.runOnIOQueue {
                        DiskScanner.readVolumeStats()
                    }
                    if !Task.isCancelled {
                        self.volumeStats = stats
                    }
                }

                tickCount &+= 1
                try? await Task.sleep(for: .milliseconds(2000))
            }
        }
    }

    public func sampleSystemNow(includeProcesses: Bool) async {
        let sampler = systemSampler
        let sampled = await DiskScanner.runOnIOQueue {
            sampler.sample(includeTopProcesses: includeProcesses, topLimit: 8)
        }
        if Task.isCancelled { return }

        let current = self.telemetry
        let mergedSnapshot = SystemSnapshot(
            timestamp: sampled.timestamp,
            memory: sampled.memory,
            cpu: sampled.cpu,
            topProcesses: includeProcesses ? sampled.topProcesses : current.snapshot.topProcesses,
            processes: includeProcesses ? sampled.processes : current.snapshot.processes,
            memoryGroups: includeProcesses ? sampled.memoryGroups : current.snapshot.memoryGroups,
            cpuGroups: includeProcesses ? sampled.cpuGroups : current.snapshot.cpuGroups,
            health: sampled.health
        )
        var next = MonitorTelemetry(
            snapshot: mergedSnapshot,
            cpuHistory: current.cpuHistory,
            memoryHistory: current.memoryHistory,
            networkDownHistory: current.networkDownHistory
        )
        self.appendMonitorSample(mergedSnapshot.cpu.totalUsage, to: &next.cpuHistory)
        self.appendMonitorSample(mergedSnapshot.memory.usedRatio, to: &next.memoryHistory)
        self.appendMonitorSample(mergedSnapshot.health.network.downloadBytesPerSec, to: &next.networkDownHistory)
        self.telemetry = next
        self.refreshPetMood(now: Date())
    }

    public func stopSystemMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    private func appendMonitorSample(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > 24 {
            history.removeFirst(history.count - 24)
        }
    }

    private func appendLog(level: LogLevel, message: String) {
        logs.append(LogEntry(level: level, message: message))
    }

    // MARK: - MenuBar Metrics & Keep Awake

    public func toggleMenuBarMetric(_ metric: MenuBarMetric) {
        var next = menuBarMetrics
        if next.contains(metric) {
            next.remove(metric)
        } else {
            next.insert(metric)
        }
        menuBarMetrics = next
    }

    public var isAnyKeepAwakeActive: Bool {
        keepAwakeState.isActive || lidSleepStatus.isSleepDisabled
    }

    public var keepAwakeStatusBadgeText: String {
        if keepAwakeState.isActive && lidSleepStatus.isSleepDisabled {
            return keepAwakeState.expiresAt == nil ? "含合盖 · 持续" : "含合盖 · \(keepAwakeState.remainingText())"
        }
        if keepAwakeState.isActive {
            return keepAwakePreventLidSleep ? "仅空闲 · \(keepAwakeState.remainingText())" : keepAwakeState.remainingText()
        }
        if lidSleepStatus.isSleepDisabled {
            return "系统已禁合盖休眠"
        }
        return "未开启"
    }

    public func toggleKeepAwake() {
        if isAnyKeepAwakeActive {
            deactivateKeepAwake()
        } else {
            activateKeepAwake(duration: keepAwakeDefaultDuration)
        }
    }

    public func activateKeepAwake(duration: KeepAwakeDuration) {
        keepAwakeDefaultDuration = duration
        lidSleepLastError = nil

        let state = keepAwakeController.activate(duration: duration, mode: keepAwakeMode, now: Date())
        keepAwakeState = state

        let currentBattery = systemSnapshot.health.battery
        lowBatteryGuardArmed = KeepAwakeSafetyEvaluator.shouldArmLowBatteryGuard(battery: currentBattery)
        if !lowBatteryGuardArmed, let battery = currentBattery {
            appendLog(
                level: .warning,
                message: "当前电量偏低（\(battery.currentPercent)%）且未接电源，已开启防休眠，请注意及时接通电源。"
            )
        }

        if !state.isActive {
            appendLog(level: .warning, message: "未能创建防休眠系统断言（IOKit IOPMAssertion）。")
        }

        if keepAwakePreventLidSleep {
            if !lidSleepStatus.isSleepDisabled {
                applyLidSleepDisabled(
                    true,
                    allowInteractiveAuth: true,
                    reason: "已开启防休眠（含合盖不休眠 · \(keepAwakeMode.displayName) · \(duration.displayName)）。"
                )
            } else {
                appendLog(
                    level: .info,
                    message: "已更新防休眠时长（含合盖不休眠 · \(keepAwakeMode.displayName) · \(duration.displayName)）。"
                )
            }
        } else if state.isActive {
            appendLog(level: .info, message: "已开启空闲防休眠：\(keepAwakeMode.displayName)（\(duration.displayName)）。")
        }
    }

    public func deactivateKeepAwake(allowInteractiveAuth: Bool = true, reason: String? = nil) {
        let wasIdleActive = keepAwakeState.isActive
        let wasLidDisabled = lidSleepStatus.isSleepDisabled
        lidSleepLastError = nil

        let next = keepAwakeController.deactivate()
        keepAwakeState = next

        if wasLidDisabled {
            applyLidSleepDisabled(
                false,
                allowInteractiveAuth: allowInteractiveAuth,
                reason: reason ?? "已关闭防休眠，恢复系统空闲与合盖休眠。"
            )
        } else if wasIdleActive {
            appendLog(level: .info, message: reason ?? "已关闭防休眠，恢复系统正常休眠。")
        }
    }

    public func deactivateKeepAwakeOnTermination() {
        _ = keepAwakeController.deactivate()
        keepAwakeState = KeepAwakeState(isActive: false, mode: keepAwakeMode, duration: keepAwakeState.duration, expiresAt: nil)
        if lidSleepStatus.isSleepDisabled && lidSleepStatus.managedByDiskGuard {
            _ = lidSleepController.restoreSilentlyOnTermination()
        }
    }

    public func setKeepAwakeMode(_ mode: KeepAwakeMode) {
        keepAwakeMode = mode
        if keepAwakeState.isActive {
            let duration = keepAwakeState.duration
            let next = keepAwakeController.activate(duration: duration, mode: mode, now: Date())
            keepAwakeState = next
            appendLog(level: .info, message: "已切换防休眠模式为「\(mode.displayName)」。")
        } else {
            keepAwakeState = KeepAwakeState(isActive: false, mode: mode, duration: keepAwakeState.duration, expiresAt: nil)
        }
    }

    public func setKeepAwakePreventLidSleep(_ enabled: Bool) {
        keepAwakePreventLidSleep = enabled
        lidSleepLastError = nil
        if enabled {
            if keepAwakeState.isActive && !lidSleepStatus.isSleepDisabled {
                applyLidSleepDisabled(true, allowInteractiveAuth: true)
            }
        } else {
            if lidSleepStatus.isSleepDisabled && lidSleepStatus.managedByDiskGuard {
                applyLidSleepDisabled(
                    false,
                    allowInteractiveAuth: true,
                    reason: "已恢复合盖休眠，保留当前空闲防休眠。"
                )
            }
        }
    }

    public func authorizeAndEnableLidSleep() {
        keepAwakePreventLidSleep = true
        lidSleepLastError = nil
        if !keepAwakeState.isActive {
            activateKeepAwake(duration: keepAwakeDefaultDuration)
        } else {
            applyLidSleepDisabled(true, allowInteractiveAuth: true)
        }
    }

    public func revokeLidSleepAuthorization() {
        guard !isUpdatingLidSleep else { return }
        isUpdatingLidSleep = true
        lidSleepLastError = nil

        let controller = lidSleepController
        lidSleepTask?.cancel()
        lidSleepTask = Task { [weak self] in
            let result = await DiskScanner.runOnIOQueue {
                controller.revokePasswordlessAuthorization(restoreNormalSleep: true)
            }
            guard let self else { return }
            self.isUpdatingLidSleep = false
            self.lidSleepStatus = result.status
            self.preferences.lidSleepPasswordlessAuthorized = result.status.isPasswordlessAuthorized
            if result.succeeded {
                self.appendLog(level: .info, message: "已撤销合盖不休眠免密授权，并恢复系统默认合盖休眠。")
            } else if !result.userCancelled {
                let msg = result.errorMessage ?? "撤销合盖免密授权失败。"
                self.lidSleepLastError = msg
                self.appendLog(level: .warning, message: msg)
            }
        }
    }

    public func syncSystemLidSleepState() async {
        let controller = lidSleepController
        let isDisabled = await DiskScanner.runOnIOQueue {
            controller.readSystemSleepDisabled()
        }
        guard !isUpdatingLidSleep else { return }
        let current = lidSleepStatus
        let next = LidSleepStatus(
            isSleepDisabled: isDisabled,
            isPasswordlessAuthorized: current.isPasswordlessAuthorized,
            managedByDiskGuard: isDisabled ? current.managedByDiskGuard : false
        )
        if next != current {
            lidSleepStatus = next
        }
    }

    private func applyLidSleepDisabled(
        _ disabled: Bool,
        allowInteractiveAuth: Bool,
        reason: String? = nil
    ) {
        guard !isUpdatingLidSleep else { return }
        isUpdatingLidSleep = true
        lidSleepLastError = nil

        let controller = lidSleepController
        let wasManaged = lidSleepStatus.managedByDiskGuard
        lidSleepTask?.cancel()
        lidSleepTask = Task { [weak self] in
            let result = await DiskScanner.runOnIOQueue {
                controller.setLidSleepDisabled(
                    disabled,
                    allowInteractiveAuth: allowInteractiveAuth,
                    previouslyManagedByDiskGuard: wasManaged
                )
            }
            guard let self else { return }
            self.isUpdatingLidSleep = false
            self.lidSleepStatus = result.status
            self.preferences.lidSleepPasswordlessAuthorized = result.status.isPasswordlessAuthorized

            if result.succeeded {
                self.lidSleepLastError = nil
                if let reason {
                    self.appendLog(level: .info, message: reason)
                } else if disabled {
                    let authNote = result.usedAdminPrompt ? "（已完成免密授权，后续支持一键切换）" : ""
                    self.appendLog(level: .info, message: "已开启合盖不休眠\(authNote)。")
                } else {
                    self.appendLog(level: .info, message: "已恢复合盖休眠。")
                }
            } else {
                let message = result.errorMessage ?? (disabled ? "启用合盖不休眠失败。" : "恢复合盖休眠失败。")
                if !result.userCancelled {
                    self.lidSleepLastError = message
                }
                self.appendLog(level: result.userCancelled ? .info : .warning, message: message)
            }
        }
    }

    // MARK: - Local Port Inspector

    public var filteredListeningPorts: [ListeningPortEntry] {
        PortInspector.filter(entries: listeningPorts, filter: portFilter, query: portSearchText)
    }

    public var commonDevPortCount: Int {
        PortInspector.filter(entries: listeningPorts, filter: .devCommon, query: "").count
    }

    public var publicBindPortCount: Int {
        listeningPorts.filter { !$0.isLoopbackOnly }.count
    }

    public var closablePortCount: Int {
        listeningPorts.filter { !$0.isProtected }.count
    }

    public func count(for filter: PortFilterTab) -> Int {
        PortInspector.filter(entries: listeningPorts, filter: filter, query: "").count
    }

    public func refreshListeningPorts() {
        portScanTask?.cancel()
        portScanGeneration &+= 1
        let generation = portScanGeneration
        isScanningPorts = true

        portScanTask = Task {
            let result = await DiskScanner.runOnIOQueue {
                PortInspector.scanListeningPorts()
            }
            if Task.isCancelled || self.portScanGeneration != generation { return }
            self.listeningPorts = result.entries
            self.portScanDuration = result.durationSeconds
            self.isScanningPorts = false
        }
    }

    public func openPortInBrowser(_ entry: ListeningPortEntry) {
        guard let url = entry.localBrowserURL else { return }
        NSWorkspace.shared.open(url)
    }

    public func copyPortAddress(_ entry: ListeningPortEntry) {
        let text = "http://localhost:\(entry.port)"
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        appendLog(level: .info, message: "已复制本地端口地址：\(text)（PID \(entry.pid) · \(entry.processName)）")
    }

    public func revealPortExecutableInFinder(_ entry: ListeningPortEntry) {
        let targetPath = entry.appBundlePath ?? entry.executablePath
        guard !targetPath.isEmpty else { return }
        let url = URL(fileURLWithPath: targetPath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    public func terminatePortProcess(_ entry: ListeningPortEntry, mode: ProcessController.TerminateMode) {
        terminateProcess(entry.asProcessEntry, mode: mode)
    }

    // MARK: - App Uninstaller

    public var filteredInstalledApps: [InstalledAppInfo] {
        let query = appSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [InstalledAppInfo]
        if query.isEmpty {
            filtered = installedApps
        } else {
            filtered = installedApps.filter { app in
                app.name.localizedCaseInsensitiveContains(query)
                    || (app.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
                    || app.bundleURL.path.localizedCaseInsensitiveContains(query)
            }
        }

        switch appSortOrder {
        case .sizeDesc:
            return filtered.sorted { lhs, rhs in
                if lhs.totalKnownBytes != rhs.totalKnownBytes {
                    return lhs.totalKnownBytes > rhs.totalKnownBytes
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .nameAsc:
            return filtered.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        case .recentDesc:
            return filtered.sorted { lhs, rhs in
                let lDate = lhs.lastModifiedDate ?? .distantPast
                let rDate = rhs.lastModifiedDate ?? .distantPast
                if lDate != rDate {
                    return lDate > rDate
                }
                return lhs.bundleSizeBytes > rhs.bundleSizeBytes
            }
        }
    }

    public var selectedUninstallApp: InstalledAppInfo? {
        guard let selectedUninstallAppID else { return nil }
        return installedApps.first(where: { $0.id == selectedUninstallAppID })
    }

    public var totalInstalledAppsBytes: Int64 {
        installedApps.reduce(0) { $0 + $1.bundleSizeBytes }
    }

    public var selectedUninstallArtifacts: [AppRelatedArtifact] {
        guard let app = selectedUninstallApp else { return [] }
        return app.artifacts.filter { selectedArtifactIDs.contains($0.id) && !$0.isProtected }
    }

    public var selectedUninstallBytes: Int64 {
        selectedUninstallArtifacts.reduce(0) { $0 + $1.sizeBytes }
    }

    public func refreshInstalledApps() {
        appScanTask?.cancel()
        appScanGeneration &+= 1
        let generation = appScanGeneration
        isScanningApps = true

        let runningSnapshot = NSWorkspace.shared.runningApplications.map {
            (bundleIdentifier: $0.bundleIdentifier, bundleURL: $0.bundleURL, pid: $0.processIdentifier)
        }
        let cache = sizeCache

        appScanTask = Task {
            let outcome = await DiskScanner.runOnIOQueue {
                let scanner = AppUninstallerScanner()
                return scanner.scanInstalledApps(sizeCache: cache, runningApps: runningSnapshot)
            }
            if Task.isCancelled || self.appScanGeneration != generation { return }

            self.installedApps = outcome.apps
            self.appScanDuration = outcome.durationSeconds
            self.isScanningApps = false

            if let currentID = self.selectedUninstallAppID,
               outcome.apps.contains(where: { $0.id == currentID }) {
                self.selectAppForUninstall(currentID, forceReloadArtifacts: true)
            } else if let firstUnprotected = outcome.apps.first(where: { !$0.isProtected }) ?? outcome.apps.first {
                self.selectAppForUninstall(firstUnprotected.id, forceReloadArtifacts: false)
            } else {
                self.selectedUninstallAppID = nil
                self.selectedArtifactIDs.removeAll()
            }
        }
    }

    public func selectAppForUninstall(_ appID: String, forceReloadArtifacts: Bool = false) {
        selectedUninstallAppID = appID
        guard let appIndex = installedApps.firstIndex(where: { $0.id == appID }) else {
            selectedArtifactIDs.removeAll()
            return
        }

        let app = installedApps[appIndex]
        if app.artifactsLoaded && !forceReloadArtifacts {
            selectedArtifactIDs = Set(app.artifacts.filter(\.isSelectedByDefault).map(\.id))
            return
        }

        artifactScanTask?.cancel()
        artifactScanGeneration &+= 1
        let generation = artifactScanGeneration
        isScanningAppArtifacts = true
        selectedArtifactIDs.removeAll()

        let otherBundleIDs = Set(
            installedApps.compactMap { other -> String? in
                guard other.id != app.id else { return nil }
                return other.bundleIdentifier?.lowercased()
            }
        )
        let cache = sizeCache

        artifactScanTask = Task {
            let artifacts = await DiskScanner.runOnIOQueue {
                let scanner = AppUninstallerScanner()
                return scanner.scanArtifacts(for: app, otherInstalledBundleIDs: otherBundleIDs, sizeCache: cache)
            }
            if Task.isCancelled || self.artifactScanGeneration != generation { return }
            self.isScanningAppArtifacts = false

            if let idx = self.installedApps.firstIndex(where: { $0.id == app.id }) {
                self.installedApps[idx].artifacts = artifacts
                self.installedApps[idx].artifactsLoaded = true
                if self.selectedUninstallAppID == app.id {
                    self.selectedArtifactIDs = Set(artifacts.filter(\.isSelectedByDefault).map(\.id))
                }
            }
        }
    }

    public func toggleArtifactSelection(_ artifactID: String) {
        guard let app = selectedUninstallApp,
              let artifact = app.artifacts.first(where: { $0.id == artifactID }),
              !artifact.isProtected else { return }
        if selectedArtifactIDs.contains(artifactID) {
            selectedArtifactIDs.remove(artifactID)
        } else {
            selectedArtifactIDs.insert(artifactID)
        }
    }

    public func selectAllArtifactsForCurrentApp() {
        guard let app = selectedUninstallApp else { return }
        selectedArtifactIDs = Set(app.artifacts.filter { !$0.isProtected }.map(\.id))
    }

    public func selectOnlyLeftoversForCurrentApp() {
        guard let app = selectedUninstallApp else { return }
        selectedArtifactIDs = Set(app.artifacts.filter { !$0.isProtected && $0.category != .appBundle }.map(\.id))
    }

    public func revealAppOrArtifactInFinder(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.open(parent)
            }
        }
    }

    public func quitRunningApp(_ app: InstalledAppInfo) {
        guard app.isRunning else { return }
        for pid in app.runningPIDs {
            if let running = NSRunningApplication(processIdentifier: pid) {
                _ = running.terminate()
            }
        }
        appendLog(level: .info, message: "已向「\(app.name)」发送退出请求。")
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            self.refreshInstalledApps()
        }
    }

    public func requestUninstallCurrentApp() {
        guard let app = selectedUninstallApp, !app.isProtected else { return }
        let selected = selectedUninstallArtifacts
        guard !selected.isEmpty else { return }
        pendingUninstallRequest = PendingUninstallRequest(app: app, artifacts: selected)
    }

    public func cancelPendingUninstall() {
        pendingUninstallRequest = nil
    }

    public func confirmPendingUninstall() {
        guard let request = pendingUninstallRequest else { return }
        pendingUninstallRequest = nil
        isUninstallingApp = true
        isLogDrawerExpanded = true

        appendLog(level: .info, message: "开始安全卸载「\(request.app.name)」（共 \(request.artifacts.count) 项，移入废纸篓）...")

        Task {
            let report = await DiskScanner.runOnIOQueue {
                AppUninstallerController().uninstall(
                    app: request.app,
                    selectedArtifacts: request.artifacts,
                    quitIfRunning: true
                )
            }

            self.isUninstallingApp = false
            for entry in report.messages {
                self.logs.append(entry)
            }

            if report.trashedCount > 0 {
                self.appendLog(
                    level: .success,
                    message: "卸载处理完成：「\(report.appName)」共移入废纸篓 \(report.trashedCount) 项（合计 \(DiskByteFormatter.string(from: report.reclaimedBytes))，跳过 \(report.skippedCount) 项）。"
                )
                self.triggerPetCleanCelebration(reclaimedBytes: report.reclaimedBytes)
            }

            let stats = await DiskScanner.runOnIOQueue {
                DiskScanner.readVolumeStats()
            }
            self.volumeStats = stats
            self.refreshInstalledApps()
        }
    }
}
