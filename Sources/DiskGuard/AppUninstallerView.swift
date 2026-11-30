import SwiftUI
import AppKit
import DiskGuardCore

struct AppUninstallerView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var hoveredAppID: String?
    @State private var hoveredArtifactID: String?

    private var filteredApps: [InstalledAppInfo] {
        viewModel.filteredInstalledApps
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbarSection
                .padding(.horizontal, 24)
                .padding(.vertical, 10)

            Divider()

            if viewModel.isScanningApps && viewModel.installedApps.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("正在扫描 /Applications 与 ~/Applications 中的应用程序...")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.installedApps.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("暂未发现第三方应用程序")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Button("重新扫描") {
                        viewModel.refreshInstalledApps()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    leftAppListPane
                        .frame(minWidth: 270, idealWidth: 310, maxWidth: 360)

                    rightArtifactDetailPane
                        .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    // MARK: - Toolbar

    private var toolbarSection: some View {
        HStack(spacing: 10) {
            if let duration = viewModel.appScanDuration, !viewModel.isScanningApps {
                Text(String(format: "共 %d 个应用 · 本体合计 %@ · %.2fs", viewModel.installedApps.count, DiskByteFormatter.string(from: viewModel.totalInstalledAppsBytes), duration))
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("扫描应用本体及 Library 支持文件、缓存、偏好、容器与启动项")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker("", selection: $viewModel.appSortOrder) {
                ForEach(AppSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .frame(width: 115)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("搜索应用名或 Bundle ID...", text: $viewModel.appSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 180)
                if !viewModel.appSearchText.isEmpty {
                    Button {
                        viewModel.appSearchText = ""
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

            Button {
                viewModel.refreshInstalledApps()
            } label: {
                Label(viewModel.isScanningApps ? "扫描中..." : "刷新", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.isScanningApps || viewModel.isUninstallingApp)
        }
    }

    // MARK: - Left App List

    private var leftAppListPane: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                if filteredApps.isEmpty {
                    Text("没有匹配「\(viewModel.appSearchText)」的应用")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.top, 40)
                } else {
                    ForEach(filteredApps) { app in
                        appRow(app)
                    }
                }
            }
            .padding(10)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private func appRow(_ app: InstalledAppInfo) -> some View {
        let isSelected = viewModel.selectedUninstallAppID == app.id
        let isHovered = hoveredAppID == app.id

        return Button {
            viewModel.selectAppForUninstall(app.id)
        } label: {
            HStack(spacing: 9) {
                AppIconView(
                    bundlePath: app.bundleURL.path,
                    fallbackSystemName: "app.fill",
                    tint: app.isProtected ? .secondary : .accentColor
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(app.name)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)

                        if app.isRunning {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 6, height: 6)
                                .help("正在运行")
                        }

                        if app.isProtected {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.orange)
                        }
                    }

                    Text(app.version.map { "v\($0)" } ?? (app.bundleIdentifier ?? DiskByteFormatter.compactPath(app.bundleURL)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : .secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Text(DiskByteFormatter.string(from: app.totalKnownBytes))
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(isSelected ? Color.white : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected
                    ? Color.accentColor
                    : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
            )
            .foregroundStyle(isSelected ? .white : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredAppID = hovering ? app.id : (hoveredAppID == app.id ? nil : hoveredAppID)
        }
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var rightArtifactDetailPane: some View {
        if let app = viewModel.selectedUninstallApp {
            VStack(spacing: 0) {
                appDetailHeader(app)
                    .padding(18)

                Divider()

                if viewModel.isScanningAppArtifacts {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在检索「\(app.name)」的关联缓存、配置与容器...")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if app.artifacts.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundStyle(.secondary)
                        Text("未发现关联文件")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(app.artifacts) { artifact in
                                artifactRow(artifact, appProtected: app.isProtected)
                            }
                        }
                        .padding(18)
                    }
                }

                Divider()

                detailActionBar(app)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "arrow.left.circle")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                Text("在左侧选择一个应用程序以查看关联文件与残留")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func appDetailHeader(_ app: InstalledAppInfo) -> some View {
        HStack(spacing: 12) {
            AppIconView(
                bundlePath: app.bundleURL.path,
                fallbackSystemName: "app.fill",
                tint: app.isProtected ? .secondary : .accentColor
            )
            .scaleEffect(1.35)
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(app.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)

                    if let version = app.version, !version.isEmpty {
                        Text("v\(version)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(Capsule())
                    }

                    if app.isRunning {
                        Text("正在运行")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Color.green.opacity(0.12))
                            .clipShape(Capsule())
                    }

                    if let reason = app.protectionReason {
                        Text(reason)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 8) {
                    if let bundleID = app.bundleIdentifier, !bundleID.isEmpty {
                        Text(bundleID)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(DiskByteFormatter.compactPath(app.bundleURL))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer()

            if app.isRunning && !app.isProtected {
                Button("先退出应用") {
                    viewModel.quitRunningApp(app)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button {
                viewModel.revealAppOrArtifactInFinder(app.bundleURL)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("在访达中显示应用本体")
        }
    }

    private func artifactRow(_ artifact: AppRelatedArtifact, appProtected: Bool) -> some View {
        let isSelected = viewModel.selectedArtifactIDs.contains(artifact.id)
        let isHovered = hoveredArtifactID == artifact.id
        let isLocked = appProtected || artifact.isProtected

        return HStack(spacing: 10) {
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .frame(width: 20)
            } else {
                Toggle("", isOn: Binding(
                    get: { isSelected },
                    set: { _ in viewModel.toggleArtifactSelection(artifact.id) }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .frame(width: 20)
            }

            Image(systemName: artifact.category.iconName)
                .font(.system(size: 12.5))
                .foregroundStyle(artifact.category == .appBundle ? Color.accentColor : .teal)
                .frame(width: 26, height: 26)
                .background((artifact.category == .appBundle ? Color.accentColor : Color.teal).opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(artifact.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)

                    Text(artifact.category.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())

                    if artifact.requiresAdmin && !isLocked {
                        Text("需管理员授权")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }

                Text(DiskByteFormatter.compactPath(artifact.url))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if isHovered {
                Button {
                    viewModel.revealAppOrArtifactInFinder(artifact.url)
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("在 Finder 中显示")
            }

            Text(DiskByteFormatter.string(from: artifact.sizeBytes))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .frame(width: 78, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isSelected ? Color.accentColor.opacity(0.06) : Color(nsColor: .controlBackgroundColor).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredArtifactID = hovering ? artifact.id : (hoveredArtifactID == artifact.id ? nil : hoveredArtifactID)
        }
        .onTapGesture {
            if !isLocked {
                viewModel.toggleArtifactSelection(artifact.id)
            }
        }
    }

    private func detailActionBar(_ app: InstalledAppInfo) -> some View {
        HStack(spacing: 10) {
            if app.isProtected {
                Label("该应用命中系统或隐私数据容器保护红线，禁止在应用内卸载。", systemImage: "lock.shield.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.orange)
                Spacer()
            } else {
                Button("全选全部") {
                    viewModel.selectAllArtifactsForCurrentApp()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isScanningAppArtifacts || app.artifacts.isEmpty)

                Button("仅选数据残留") {
                    viewModel.selectOnlyLeftoversForCurrentApp()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isScanningAppArtifacts || app.artifacts.count <= 1)

                Spacer()

                let count = viewModel.selectedUninstallArtifacts.count
                let totalStr = DiskByteFormatter.string(from: viewModel.selectedUninstallBytes)

                Button {
                    viewModel.requestUninstallCurrentApp()
                } label: {
                    if viewModel.isUninstallingApp {
                        Label("正在卸载...", systemImage: "hourglass")
                    } else {
                        Label("移入废纸篓卸载 (\(count) 项 · \(totalStr))", systemImage: "trash")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.regular)
                .disabled(count == 0 || viewModel.isScanningAppArtifacts || viewModel.isUninstallingApp)
            }
        }
    }
}

struct ConfirmUninstallSheet: View {
    let request: PendingUninstallRequest
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.red)

                VStack(alignment: .leading, spacing: 3) {
                    Text("确认安全卸载「\(request.app.name)」？")
                        .font(.system(size: 16, weight: .semibold))
                    Text("共将 \(request.artifacts.count) 个项目移入废纸篓（合计 \(DiskByteFormatter.string(from: request.totalBytes))），可在访达恢复。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if request.app.isRunning || request.requiresAdmin {
                VStack(alignment: .leading, spacing: 5) {
                    if request.app.isRunning {
                        Label("检测到应用正在运行，确认前将先向其发送安全退出请求，并先卸载选中的后台启动项。", systemImage: "bolt.circle")
                            .font(.system(size: 12))
                    }
                    if request.requiresAdmin {
                        Label("部分目录（如 /Applications 或全局启动项）需要弹出 macOS 管理员授权（密码或 Touch ID）。", systemImage: "lock.shield")
                            .font(.system(size: 12))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("将移入废纸篓的路径")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(request.artifacts) { artifact in
                            HStack(spacing: 8) {
                                Image(systemName: artifact.category.iconName)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(artifact.displayName)
                                        .font(.system(size: 12.5, weight: .medium))
                                    Text(artifact.url.path)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer()

                                Text(DiskByteFormatter.string(from: artifact.sizeBytes))
                                    .font(.system(size: 12).monospacedDigit())
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 220)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
            }

            HStack {
                Spacer()
                Button("取消") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button("移至废纸篓 (\(DiskByteFormatter.string(from: request.totalBytes)))") {
                    onConfirm()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560)
    }
}
