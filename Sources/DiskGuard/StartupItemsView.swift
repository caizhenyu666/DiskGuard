import SwiftUI
import AppKit
import DiskGuardCore

struct StartupItemsView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var expandedItemIDs: Set<String> = []
    @State private var hoveredID: String?

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 12)

            Divider()

            toolbarSection
                .padding(.horizontal, 24)
                .padding(.vertical, 10)

            Divider()

            contentListSection
        }
    }

    // MARK: - Header & Summary Cards

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("启动项检查与后台自启管理")
                    .font(.system(size: 13, weight: .semibold))
                Text("· 排查偷跑驻留进程与卸载残余，系统核心项已锁定不可操作")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                Spacer()

                if let duration = viewModel.startupScanDuration, !viewModel.isScanningStartup {
                    Text(String(format: "扫描耗时 %.2fs", duration))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Button {
                    viewModel.openLoginItemsSystemSettings()
                } label: {
                    Label("系统登录项设置", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("打开 macOS「系统设置 → 通用 → 登录项与扩展」")

                Button {
                    viewModel.refreshStartupItems(forceProcessSample: true)
                } label: {
                    Label(viewModel.isScanningStartup ? "扫描中..." : "重新扫描", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isScanningStartup)
            }

            HStack(spacing: 10) {
                summaryTile(
                    title: "第三方启动项",
                    value: "\(viewModel.thirdPartyStartupCount)",
                    subtitle: "含用户/全局代理与登录项",
                    tint: .accentColor
                )
                summaryTile(
                    title: "正在后台运行",
                    value: "\(viewModel.runningThirdPartyStartupCount)",
                    subtitle: "已交叉匹配实时进程",
                    tint: viewModel.runningThirdPartyStartupCount > 0 ? .green : .secondary
                )
                summaryTile(
                    title: "卸载残余项",
                    value: "\(viewModel.orphanStartupCount)",
                    subtitle: "目标程序缺失的残留配置",
                    tint: viewModel.orphanStartupCount > 0 ? .orange : .secondary
                )
                summaryTile(
                    title: "系统保护项",
                    value: "\(viewModel.protectedStartupCount)",
                    subtitle: "必要组件锁定仅只读展示",
                    tint: .secondary
                )
            }
        }
    }

    private func summaryTile(title: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Toolbar

    private var toolbarSection: some View {
        HStack(spacing: 8) {
            ForEach(StartupFilterTab.allCases) { tab in
                let isSelected = viewModel.startupFilter == tab
                Button {
                    viewModel.startupFilter = tab
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.title)
                        Text("\(viewModel.count(for: tab))")
                            .font(.system(size: 11).monospacedDigit())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                            .clipShape(Capsule())
                    }
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isSelected ? Color.accentColor : Color.primary.opacity(0.05))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("搜索名称、Label 或路径...", text: $viewModel.startupSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 190)
                if !viewModel.startupSearchText.isEmpty {
                    Button {
                        viewModel.startupSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )
        }
    }

    // MARK: - Content List

    private var contentListSection: some View {
        let groups = viewModel.visibleStartupGroups
        let hasAnyVisible = groups.contains { !viewModel.filteredStartupItems(for: $0).isEmpty }

        return Group {
            if viewModel.isScanningStartup && viewModel.startupItems.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("正在检查 LaunchAgents、LaunchDaemons 与登录项...")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !hasAnyVisible {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(emptyStateMessage)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if case .permissionDenied = viewModel.loginItemsAccess,
                           groups.contains(.loginItems) {
                            automationPermissionBanner
                        }

                        ForEach(groups) { group in
                            let groupItems = viewModel.filteredStartupItems(for: group)
                            if !groupItems.isEmpty {
                                groupSectionView(group: group, items: groupItems)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                }
            }
        }
    }

    private var emptyStateMessage: String {
        let query = viewModel.startupSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            return "没有匹配「\(query)」的启动项"
        }
        switch viewModel.startupFilter {
        case .orphans:
            return "未检测到程序缺失的卸载残余启动项"
        case .running:
            return "当前没有正在后台运行的第三方启动项"
        default:
            return "当前分类暂无启动项"
        }
    }

    private var automationPermissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 14))
            VStack(alignment: .leading, spacing: 1) {
                Text("未获「自动化 (System Events)」权限，暂无法读取传统「登录时打开」列表")
                    .font(.system(size: 12, weight: .medium))
                Text("LaunchAgents / LaunchDaemons 仍可正常管理；如需读取或移除传统登录项，请在隐私设置中允许 DiskGuard 控制 System Events。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("前往隐私设置") {
                viewModel.openAutomationPrivacySettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("重试") {
                viewModel.refreshStartupItems()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }

    private func groupSectionView(group: StartupGroupCategory, items: [StartupItem]) -> some View {
        let isCollapsed = viewModel.collapsedStartupGroups.contains(group) && viewModel.startupFilter != .protected
        let runningCount = items.filter { $0.runtime.isRunning }.count

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.toggleStartupGroupCollapsed(group)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)

                    Image(systemName: group.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(groupTint(group))

                    Text(group.title)
                        .font(.system(size: 13, weight: .semibold))

                    Text("· \(group.subtitle)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer()

                    if runningCount > 0 && group != .systemProtected {
                        Text("\(runningCount) 项运行中")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.12))
                            .clipShape(Capsule())
                    }

                    Text("\(items.count) 项")
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Color(nsColor: .controlBackgroundColor))

            if !isCollapsed {
                Divider()
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        startupItemRow(item)
                        if item.id != items.last?.id {
                            Divider().padding(.leading, 48)
                        }
                    }
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func startupItemRow(_ item: StartupItem) -> some View {
        let isExpanded = expandedItemIDs.contains(item.id)
        let isMutating = viewModel.mutatingStartupItemIDs.contains(item.id)
        let isHovered = hoveredID == item.id

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        toggleExpanded(item.id)
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 20)
                }
                .buttonStyle(.plain)

                AppIconView(
                    bundlePath: item.appBundlePath,
                    fallbackSystemName: fallbackIconName(for: item),
                    tint: item.isProtected ? .secondary : (item.isOrphan ? .orange : .accentColor)
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.displayName)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)

                        statusBadges(for: item)
                    }

                    HStack(spacing: 6) {
                        Text(item.kind.shortTag)
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.secondary)
                        Text(item.label)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if item.plistURL != nil || item.executablePath != nil {
                            Text("·")
                                .foregroundStyle(.secondary)
                            Text(item.displayPath)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                rowActionControls(item: item, isMutating: isMutating, isHovered: isHovered)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isHovered ? Color.primary.opacity(0.03) : Color.clear)
            .contentShape(Rectangle())
            .onHover { hovering in
                hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID)
            }
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.14)) {
                    toggleExpanded(item.id)
                }
            }
            .contextMenu {
                if item.revealURL != nil {
                    Button {
                        viewModel.revealStartupItemInFinder(item)
                    } label: {
                        Label("在 Finder 中显示", systemImage: "folder")
                    }
                }
                Button {
                    viewModel.copyStartupItemPath(item)
                } label: {
                    Label("复制路径 / Label", systemImage: "doc.on.doc")
                }

                if item.canToggle && item.isEnabled != nil {
                    Divider()
                    let nextEnable = !(item.isEnabled ?? true)
                    Button {
                        viewModel.toggleStartupItem(item, enable: nextEnable)
                    } label: {
                        Label(nextEnable ? "启用此启动项" : "禁用此启动项", systemImage: nextEnable ? "play.circle" : "pause.circle")
                    }
                }

                if item.canTrash {
                    Divider()
                    Button(role: .destructive) {
                        viewModel.requestTrashStartupItem(item)
                    } label: {
                        Label("将配置移入废纸篓", systemImage: "trash")
                    }
                }

                if item.canRemoveLoginItem {
                    Divider()
                    Button(role: .destructive) {
                        viewModel.requestRemoveLoginItem(item)
                    } label: {
                        Label("从登录列表移除", systemImage: "minus.circle")
                    }
                }
            }

            if isExpanded {
                expandedDetailView(for: item)
            }
        }
    }

    @ViewBuilder
    private func statusBadges(for item: StartupItem) -> some View {
        if item.runtime.isRunning {
            let pidText = item.runtime.pid.map { "运行中 PID \($0)" } ?? "后台运行中"
            pillLabel(pidText, color: .green)
        }
        if item.isOrphan {
            pillLabel("程序缺失 · 卸载残余", color: .red)
        }
        if item.triggers.keepAlive && !item.isProtected {
            pillLabel("常驻保活", color: .orange)
        } else if item.triggers.runAtLoad && !item.isProtected && item.kind != .appSelfLoginItem && item.kind != .legacyLoginItem {
            pillLabel("开机自启", color: .blue)
        }
        if item.requiresAdminForToggle && !item.isProtected {
            pillLabel("需管理员", color: .purple)
        }
        if let reason = item.protectionReason {
            pillLabel(reason, color: .secondary)
        }
    }

    @ViewBuilder
    private func rowActionControls(item: StartupItem, isMutating: Bool, isHovered: Bool) -> some View {
        HStack(spacing: 6) {
            if isMutating {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 20)
            }

            if item.revealURL != nil && (isHovered || item.isProtected || item.capability == .openSystemSettings) {
                Button {
                    viewModel.revealStartupItemInFinder(item)
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("在 Finder 中显示")
            }

            switch item.capability {
            case .directToggleAndTrash, .directToggleAdminTrash, .adminToggleAndTrash:
                if item.canTrash {
                    Button {
                        viewModel.requestTrashStartupItem(item)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(isMutating)
                    .help(item.requiresAdminForTrash ? "将配置移入废纸篓（需管理员授权）" : "将配置移入废纸篓")
                }

                Toggle("", isOn: Binding(
                    get: { item.isEnabled ?? false },
                    set: { newValue in
                        viewModel.toggleStartupItem(item, enable: newValue)
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(isMutating)
                .help(item.requiresAdminForToggle ? "切换自启状态（需管理员授权）" : "启用或禁用此启动项")

            case .selfLoginToggle:
                Toggle("", isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: { newValue in
                        viewModel.toggleStartupItem(item, enable: newValue)
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help("控制 DiskGuard 是否随登录启动")

            case .directRemoveLoginItem:
                Button {
                    viewModel.requestRemoveLoginItem(item)
                } label: {
                    Text("移除")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(isMutating)
                .help("从「登录时打开」列表移除")

            case .openSystemSettings:
                Button {
                    viewModel.openLoginItemsSystemSettings()
                } label: {
                    Label("系统设置", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("受 macOS 系统保护，请在「系统设置 → 登录项与扩展」管理")

            case .protectedReadOnly:
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10.5))
                    Text("不可操作")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.05))
                .clipShape(Capsule())
            }
        }
    }

    private func expandedDetailView(for item: StartupItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            detailRow(label: "Label 标识", value: item.label)
            if let plistPath = item.plistURL?.path {
                detailRow(label: "配置文件", value: plistPath)
            }
            if let execPath = item.executablePath, !execPath.isEmpty {
                detailRow(label: "可执行路径", value: execPath)
            }
            if !item.programArguments.isEmpty {
                detailRow(label: "启动命令", value: item.programArguments.joined(separator: " "))
            }
            if let exitStatus = item.runtime.lastExitStatus {
                detailRow(label: "上次退出码", value: "\(exitStatus)")
            }
            if !item.triggers.badges.isEmpty {
                detailRow(label: "触发策略", value: item.triggers.badges.joined(separator: " · "))
            }

            HStack(spacing: 8) {
                Button("复制路径") {
                    viewModel.copyStartupItemPath(item)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                if item.revealURL != nil {
                    Button("在 Finder 中显示") {
                        viewModel.revealStartupItemInFinder(item)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                Spacer()
            }
            .padding(.top, 2)
        }
        .padding(.leading, 56)
        .padding(.trailing, 16)
        .padding(.bottom, 10)
        .padding(.top, 2)
        .background(Color.primary.opacity(0.02))
    }

    private func detailRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
    }

    private func pillLabel(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }

    private func groupTint(_ group: StartupGroupCategory) -> Color {
        switch group {
        case .userAgents: return .blue
        case .globalServices: return .purple
        case .loginItems: return .teal
        case .systemProtected: return .secondary
        }
    }

    private func fallbackIconName(for item: StartupItem) -> String {
        switch item.kind {
        case .userLaunchAgent: return "gearshape.2"
        case .globalLaunchAgent: return "gearshape.2.fill"
        case .globalLaunchDaemon: return "server.rack"
        case .legacyLoginItem, .appSelfLoginItem, .embeddedLoginItem: return "app.badge.checkmark"
        case .systemLaunchAgent, .systemLaunchDaemon: return "lock.shield"
        }
    }

    private func toggleExpanded(_ id: String) {
        if expandedItemIDs.contains(id) {
            expandedItemIDs.remove(id)
        } else {
            expandedItemIDs.insert(id)
        }
    }
}
