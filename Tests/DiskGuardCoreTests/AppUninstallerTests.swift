import Foundation
import Testing
@testable import DiskGuardCore

@Suite("AppUninstaller Tests")
struct AppUninstallerTests {
    @Test("AppUninstallerSafetyGuard protects System, DiskGuard self, WeChat/DingTalk, symlinks, git, and shared roots")
    func safetyGuardProtections() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("diskguard-uninstall-guard-\(UUID().uuidString)")
        let home = tempRoot.appendingPathComponent("home")
        let apps = tempRoot.appendingPathComponent("Applications")
        let userApps = home.appendingPathComponent("Applications")
        let caches = home.appendingPathComponent("Library/Caches")
        let desktop = home.appendingPathComponent("Desktop")
        let ssh = home.appendingPathComponent(".ssh")
        let wechatContainer = home.appendingPathComponent("Library/Containers/com.tencent.xinWeChat")
        let selfApp = apps.appendingPathComponent("DiskGuard.app")
        let validApp = apps.appendingPathComponent("DemoTool.app")
        let validCache = caches.appendingPathComponent("com.example.demotool")
        let gitCache = caches.appendingPathComponent("com.example.gitdir")
        let symlinkCache = caches.appendingPathComponent("com.example.symlink")

        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try fm.createDirectory(at: apps, withIntermediateDirectories: true)
        try fm.createDirectory(at: userApps, withIntermediateDirectories: true)
        try fm.createDirectory(at: caches, withIntermediateDirectories: true)
        try fm.createDirectory(at: desktop, withIntermediateDirectories: true)
        try fm.createDirectory(at: ssh, withIntermediateDirectories: true)
        try fm.createDirectory(at: wechatContainer, withIntermediateDirectories: true)
        try fm.createDirectory(at: selfApp, withIntermediateDirectories: true)
        try fm.createDirectory(at: validApp, withIntermediateDirectories: true)
        try fm.createDirectory(at: validCache, withIntermediateDirectories: true)
        try fm.createDirectory(at: gitCache.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: symlinkCache, withDestinationURL: validCache)

        defer { try? fm.removeItem(at: tempRoot) }

        let guardObj = AppUninstallerSafetyGuard(
            homeDirectory: home,
            applicationsDirectory: apps,
            userApplicationsDirectory: userApps,
            globalLaunchAgentsDirectory: tempRoot.appendingPathComponent("GlobalLaunchAgents"),
            selfBundleURL: selfApp
        )

        #expect(guardObj.appProtectionReason(bundleURL: URL(fileURLWithPath: "/System/Applications/Safari.app"), bundleIdentifier: "com.apple.Safari") != nil)
        #expect(guardObj.appProtectionReason(bundleURL: selfApp, bundleIdentifier: "com.local.diskguard") != nil)
        #expect(guardObj.appProtectionReason(bundleURL: apps.appendingPathComponent("WeChat.app"), bundleIdentifier: "com.tencent.xinWeChat") != nil)
        #expect(guardObj.appProtectionReason(bundleURL: apps.appendingPathComponent("DingTalk.app"), bundleIdentifier: "com.alibaba.DingTalkMac") != nil)
        #expect(guardObj.appProtectionReason(bundleURL: validApp, bundleIdentifier: "com.example.demotool") == nil)

        let demoInfo = InstalledAppInfo(
            name: "DemoTool",
            bundleIdentifier: "com.example.demotool",
            version: "1.0",
            bundleURL: validApp,
            bundleSizeBytes: 100,
            lastModifiedDate: nil,
            isRunning: false,
            runningPIDs: [],
            isProtected: false,
            protectionReason: nil
        )

        // Valid app & cache pass
        _ = try guardObj.validateArtifact(url: validApp, forApp: demoInfo)
        _ = try guardObj.validateArtifact(url: validCache, forApp: demoInfo)

        // Shared container root rejected
        #expect(throws: UninstallerGuardRejection.self) {
            try guardObj.validateArtifact(url: caches, forApp: demoInfo)
        }
        // Symlink rejected
        #expect(throws: UninstallerGuardRejection.symbolicLinkRejected(symlinkCache.standardizedFileURL.path)) {
            try guardObj.validateArtifact(url: symlinkCache, forApp: demoInfo)
        }
        // Git directory rejected
        #expect(throws: UninstallerGuardRejection.containsGitRepository(gitCache.resolvingSymlinksInPath().standardizedFileURL.path)) {
            try guardObj.validateArtifact(url: gitCache, forApp: demoInfo)
        }
        // Protected subtrees rejected
        #expect(throws: UninstallerGuardRejection.self) {
            try guardObj.validateArtifact(url: desktop, forApp: demoInfo)
        }
        #expect(throws: UninstallerGuardRejection.self) {
            try guardObj.validateArtifact(url: ssh, forApp: demoInfo)
        }
        #expect(throws: UninstallerGuardRejection.self) {
            try guardObj.validateArtifact(url: wechatContainer, forApp: demoInfo)
        }
    }

    @Test("Artifact matching prevents false positives and cross-app collisions")
    func artifactMatchingRules() {
        let others: Set<String> = ["com.example.otherapp"]

        #expect(AppUninstallerScanner.matchesArtifactName(
            candidateName: "com.example.mytool",
            category: .applicationSupport,
            bundleIdentifier: "com.example.mytool",
            appName: "MyTool",
            otherInstalledBundleIDs: others
        ))
        #expect(AppUninstallerScanner.matchesArtifactName(
            candidateName: "com.example.mytool.helper.plist",
            category: .preferences,
            bundleIdentifier: "com.example.mytool",
            appName: "MyTool",
            otherInstalledBundleIDs: others
        ))
        #expect(AppUninstallerScanner.matchesArtifactName(
            candidateName: "TEAM123.com.example.mytool",
            category: .groupContainers,
            bundleIdentifier: "com.example.mytool",
            appName: "MyTool",
            otherInstalledBundleIDs: others
        ))
        #expect(AppUninstallerScanner.matchesArtifactName(
            candidateName: "MyTool",
            category: .caches,
            bundleIdentifier: "com.example.mytool",
            appName: "MyTool",
            otherInstalledBundleIDs: others
        ))

        // Generic short word must not match
        #expect(!AppUninstallerScanner.matchesArtifactName(
            candidateName: "App",
            category: .applicationSupport,
            bundleIdentifier: "com.example.app",
            appName: "App",
            otherInstalledBundleIDs: others
        ))
        #expect(!AppUninstallerScanner.matchesArtifactName(
            candidateName: "Data",
            category: .caches,
            bundleIdentifier: "com.example.data",
            appName: "Data",
            otherInstalledBundleIDs: others
        ))

        // Another installed app's bundle ID must not match
        #expect(!AppUninstallerScanner.matchesArtifactName(
            candidateName: "com.example.otherapp.plist",
            category: .preferences,
            bundleIdentifier: "com.example.other",
            appName: "Other",
            otherInstalledBundleIDs: others
        ))
    }

    @Test("Sandbox scan and uninstall collects app + leftovers and routes via trashHandler")
    func sandboxScanAndUninstall() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("diskguard-uninstall-flow-\(UUID().uuidString)")
        let home = tempRoot.appendingPathComponent("home")
        let apps = tempRoot.appendingPathComponent("Applications")
        let userApps = home.appendingPathComponent("Applications")
        let appBundle = apps.appendingPathComponent("WidgetStudio.app")
        let contentsDir = appBundle.appendingPathComponent("Contents")
        let appSupport = home.appendingPathComponent("Library/Application Support/WidgetStudio")
        let cacheDir = home.appendingPathComponent("Library/Caches/com.example.widgetstudio")
        let prefFile = home.appendingPathComponent("Library/Preferences/com.example.widgetstudio.plist")

        try fm.createDirectory(at: contentsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: userApps, withIntermediateDirectories: true)
        try fm.createDirectory(at: appSupport, withIntermediateDirectories: true)
        try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: prefFile.deletingLastPathComponent(), withIntermediateDirectories: true)

        defer { try? fm.removeItem(at: tempRoot) }

        let plist: [String: Any] = [
            "CFBundleIdentifier": "com.example.widgetstudio",
            "CFBundleName": "WidgetStudio",
            "CFBundleShortVersionString": "2.4.1"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))
        try Data(repeating: 65, count: 4096).write(to: appSupport.appendingPathComponent("db.sqlite"))
        try Data(repeating: 66, count: 2048).write(to: cacheDir.appendingPathComponent("img.bin"))
        try Data(repeating: 67, count: 256).write(to: prefFile)

        let guardObj = AppUninstallerSafetyGuard(
            homeDirectory: home,
            applicationsDirectory: apps,
            userApplicationsDirectory: userApps,
            globalLaunchAgentsDirectory: tempRoot.appendingPathComponent("GlobalLaunchAgents"),
            selfBundleURL: apps.appendingPathComponent("DiskGuard.app")
        )
        let scanner = AppUninstallerScanner(safetyGuard: guardObj)
        let scan = scanner.scanInstalledApps(runningApps: [])
        #expect(scan.apps.count == 1)
        let app = try #require(scan.apps.first)
        #expect(app.name == "WidgetStudio")
        #expect(app.bundleIdentifier == "com.example.widgetstudio")
        #expect(app.version == "2.4.1")
        #expect(!app.isProtected)

        let artifacts = scanner.scanArtifacts(for: app, otherInstalledBundleIDs: [])
        #expect(artifacts.count == 4)

        var trashedPaths: [String] = []
        let controller = AppUninstallerController(safetyGuard: guardObj)
        let report = controller.uninstall(
            app: app,
            selectedArtifacts: artifacts,
            quitIfRunning: false,
            trashHandler: { url in
                trashedPaths.append(url.path)
                return url
            }
        )
        #expect(report.trashedCount == 4)
        #expect(report.skippedCount == 0)
        #expect(trashedPaths.count == 4)
    }
}
