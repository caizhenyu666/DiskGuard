import SwiftUI
import AppKit
import DiskGuardCore

struct PortInspectorView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var hoveredID: String?

    private var filteredPorts: [ListeningPortEntry] {
        viewModel.filteredListeningPorts
    }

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

            portListSection
        }
    }

    // MARK: - Header Summary Cards

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let duration = viewModel.portScanDuration, !viewModel.isScanningPorts {
                    Text(String(format: "共检测到 %d 个 TCP 监听端口 · 耗时 %.2fs（纯本地 libproc 枚举，零外网请求）", viewModel.listeningPorts.count, duration))
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("纯本地排查正在监听的 TCP 端口，支持快速浏览器访问与安全终止占用进程")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    viewModel.refreshListeningPorts()
                } label: {
                    Label(viewModel.isScanningPorts ? "扫描中..." : "刷新端口", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isScanningPorts)
            }

            HStack(spacing: 10) {
                summaryTile(
                    title: "监听端口总数",
                    value: "\(viewModel.listeningPorts.count)",
                    subtitle: "当前处于 LISTEN 状态",
                    tint: .accentColor
                )
                summaryTile(
                    title: "常用开发端口",
                    value: "\(viewModel.commonDevPortCount)",
                    subtitle: "Web / DB / AI 本地服务",
                    tint: .teal
                )
                summaryTile(
                    title: "对外网卡监听",
                    value: "\(viewModel.publicBindPortCount)",
                    subtitle: "绑定 * 或局域网地址",
                    tint: viewModel.publicBindPortCount > 0 ? .orange : .secondary
                )
                summaryTile(
                    title: "可安全释放",
                    value: "\(viewModel.closablePortCount)",
                    subtitle: "非系统保护进程端口",
                    tint: .blue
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
            ForEach(PortFilterTab.allCases) { tab in
                let isSelected = viewModel.portFilter == tab
                Button {
                    viewModel.portFilter = tab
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
                TextField("搜索端口号（如 3000）、进程名或路径...", text: $viewModel.portSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 230)
                if !viewModel.portSearchText.isEmpty {
                    Button {
                        viewModel.portSearchText = ""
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

    // MARK: - List

    private var portListSection: some View {
        Group {
            if viewModel.isScanningPorts && viewModel.listeningPorts.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("正在扫描本地监听端口...")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredPorts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "network.slash")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(viewModel.portSearchText.isEmpty ? "当前筛选下暂无监听端口" : "未找到匹配「\(viewModel.portSearchText)」的端口或进程")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredPorts) { entry in
                            portRow(entry)
                            if entry.id != filteredPorts.last?.id {
                                Divider().padding(.leading, 120)
                            }
                        }
                    }
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                }
            }
        }
    }

    private func portRow(_ entry: ListeningPortEntry) -> some View {
        let isHovered = hoveredID == entry.id

        return HStack(spacing: 12) {
            Text(":\(entry.port)")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(entry.isLoopbackOnly ? Color.teal : Color.orange)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .frame(minWidth: 74)
                .background((entry.isLoopbackOnly ? Color.teal : Color.orange).opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            AppIconView(
                bundlePath: entry.appBundlePath,
                fallbackSystemName: "terminal",
                tint: entry.isProtected ? .secondary : .accentColor
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.processName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)

                    Text("PID \(entry.pid)")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())

                    if let hint = entry.knownServiceHint {
                        Text(hint)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.blue.opacity(0.12))
                            .clipShape(Capsule())
                    }

                    Text(entry.family.badgeText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(Capsule())

                    if entry.isProtected {
                        Label("受保护", systemImage: "lock.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 6) {
                    Text(entry.addressDisplay)
                        .foregroundStyle(entry.isLoopbackOnly ? Color.secondary : Color.orange)
                    if !entry.executablePath.isEmpty {
                        Text("·")
                            .foregroundStyle(.secondary)
                        Text(DiskByteFormatter.compactPath(URL(fileURLWithPath: entry.executablePath)))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .font(.system(size: 11))
            }

            Spacer(minLength: 10)

            HStack(spacing: 5) {
                Button {
                    viewModel.openPortInBrowser(entry)
                } label: {
                    Image(systemName: "safari")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("在浏览器打开 http://localhost:\(entry.port)")

                Button {
                    viewModel.copyPortAddress(entry)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("复制 http://localhost:\(entry.port)")

                if !entry.executablePath.isEmpty {
                    Button {
                        viewModel.revealPortExecutableInFinder(entry)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("在访达中定位进程")
                }

                if !entry.isProtected {
                    Button("退出") {
                        viewModel.terminatePortProcess(entry, mode: .graceful)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("发送 SIGTERM 安全退出占用进程")

                    Button("强杀") {
                        viewModel.terminatePortProcess(entry, mode: .force)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .controlSize(.mini)
                    .help("强制结束占用进程（需二次确认）")
                }
            }
            .opacity(isHovered ? 1.0 : 0.78)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(isHovered ? Color.primary.opacity(0.03) : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredID = hovering ? entry.id : (hoveredID == entry.id ? nil : hoveredID)
        }
        .contextMenu {
            Button {
                viewModel.openPortInBrowser(entry)
            } label: {
                Label("在浏览器打开 localhost:\(entry.port)", systemImage: "safari")
            }

            Button {
                viewModel.copyPortAddress(entry)
            } label: {
                Label("复制 http://localhost:\(entry.port)", systemImage: "doc.on.doc")
            }

            if !entry.executablePath.isEmpty {
                Button {
                    viewModel.revealPortExecutableInFinder(entry)
                } label: {
                    Label("在 Finder 中定位进程", systemImage: "folder")
                }
            }

            if !entry.isProtected {
                Divider()
                Button {
                    viewModel.terminatePortProcess(entry, mode: .graceful)
                } label: {
                    Label("安全退出进程 (SIGTERM)", systemImage: "xmark.circle")
                }
                Button(role: .destructive) {
                    viewModel.terminatePortProcess(entry, mode: .force)
                } label: {
                    Label("强制结束进程 (SIGKILL)", systemImage: "bolt.slash")
                }
            }
        }
    }
}
