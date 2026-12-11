import Foundation
import Darwin

struct WeChatAccount: Identifiable, Hashable {
    let id: String              // "<containerPath>|<dbDirPath>"
    let appName: String
    let bundleID: String
    let containerPath: String
    let dbDirPath: String
    let accountHash: String
    let lastModified: Date
    let messageFileCount: Int

    var label: String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        let shortHash = String(accountHash.prefix(8))
        return "\(appName) · \(shortHash) (\(messageFileCount)库, \(f.string(from: lastModified)))"
    }
}

/// Opens WeChat's own data container via worse_query (through the vendored WCSandbox),
/// discovers all WeChat accounts across installed WeChat containers, and copies the
/// selected (or most recently active) account's databases into a private temp folder.
enum WeChatAccess {
    static let selectedAccountKey = "selectedWeChatAccountID"

    struct Status {
        var buildPatched: Bool
        var buildString: String
        var appGroup: String?
        var apps: [String]
        var accounts: [WeChatAccount]
        var activeAccountID: String?
        var containerPath: String?
        var dbFound: Bool
        var detail: String
    }

    private static func osBuild() -> String {
        var size: Int = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("kern.osversion", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    private static func isPatched(_ build: String) -> Bool {
        guard build.hasPrefix("24C") else { return build > "24C5049" }
        let digits = build.dropFirst(3).prefix { $0.isNumber }
        guard let n = Int(digits) else { return false }
        return n >= 5049
    }

    static func checkStatus() -> Status {
        let build = osBuild()
        let patched = isPatched(build)
        let group = WCResolvedAppGroup()
        let apps = WCWeChatApps()
        var detail = "build=\(build) patched=\(patched) group=\(group ?? "nil") apps=\(apps.count)"

        guard !patched else {
            return Status(buildPatched: true, buildString: build, appGroup: group,
                          apps: apps.map(\.displayName), accounts: [], activeAccountID: nil,
                          containerPath: nil, dbFound: false,
                          detail: detail + "\n此系统版本已修补 worse_query，无法直接访问微信容器")
        }
        guard !apps.isEmpty else {
            return Status(buildPatched: false, buildString: build, appGroup: group,
                          apps: [], accounts: [], activeAccountID: nil,
                          containerPath: nil, dbFound: false,
                          detail: detail + "\n没找到微信（未安装，或 LaunchServices 枚举不到）")
        }

        var allAccounts: [WeChatAccount] = []
        var notes: [String] = []
        var firstContainer: String?

        for app in apps {
            if firstContainer == nil { firstContainer = app.containerPath }
            var method: NSString?
            let handle = WCGrantAccess(app.containerPath, &method)
            detail += "\napp=\(app.displayName)(\(app.bundleID)) access=\(handle >= 0 ? "ok" : "failed(\(method ?? "?"))")"
            guard handle >= 0 else { continue }
            defer { WCReleaseAccess(handle) }

            let found = findAllAccounts(in: app, notes: &notes)
            allAccounts.append(contentsOf: found)
        }

        allAccounts.sort(by: accountSort)
        let savedID = UserDefaults.standard.string(forKey: selectedAccountKey)
        let active = allAccounts.first(where: { $0.id == savedID }) ?? allAccounts.first

        detail += "\n发现账号数=\(allAccounts.count)"
        for acc in allAccounts {
            let mark = (acc.id == active?.id) ? "*" : " "
            detail += "\n \(mark) \(acc.label) -> \(acc.dbDirPath)"
        }
        if allAccounts.isEmpty && !notes.isEmpty {
            detail += "\n" + notes.joined(separator: "\n")
        }

        return Status(
            buildPatched: false,
            buildString: build,
            appGroup: group,
            apps: apps.map(\.displayName),
            accounts: allAccounts,
            activeAccountID: active?.id,
            containerPath: active?.containerPath ?? firstContainer,
            dbFound: !allAccounts.isEmpty,
            detail: detail
        )
    }

    private static func accountSort(_ a: WeChatAccount, _ b: WeChatAccount) -> Bool {
        if (a.messageFileCount > 0) != (b.messageFileCount > 0) {
            return a.messageFileCount > 0
        }
        if a.lastModified != b.lastModified {
            return a.lastModified > b.lastModified
        }
        return a.messageFileCount > b.messageFileCount
    }

    private static func findAllAccounts(in app: WCWeChatApp, notes: inout [String]) -> [WeChatAccount] {
        let container = app.containerPath
        var seenDirs: Set<String> = []
        var dirs: [String] = []

        func addDirIfValid(_ dirPath: String) {
            let std = URL(fileURLWithPath: dirPath).standardizedFileURL.path
            guard !seenDirs.contains(std) else { return }
            let contactPath = (std as NSString).appendingPathComponent("WCDB_Contact.sqlite")
            if access(contactPath, R_OK) == 0 {
                seenDirs.insert(std)
                dirs.append(std)
            }
        }

        // 1. Direct probes for <container>/{Documents,Library/WechatPrivate,Library/Caches,Library}/<accountHash>/DB
        let bases = ["Documents", "Library/WechatPrivate", "Library/Caches", "Library"]
        for rel in bases {
            let basePath = (container as NSString).appendingPathComponent(rel)
            let children = listDirPOSIX(basePath)
            if !children.isEmpty {
                notes.append("\(rel): \(children.prefix(8).joined(separator: ", "))")
            }
            for child in children {
                let childPath = (basePath as NSString).appendingPathComponent(child)
                addDirIfValid((childPath as NSString).appendingPathComponent("DB"))
                addDirIfValid(childPath)
            }
        }

        // 2. Fallback POSIX walk if nothing matched standard bases
        if dirs.isEmpty {
            var budget = 60_000
            var hits: [String] = []
            walkAllPOSIX(dir: container, depth: 0, maxDepth: 10, budget: &budget, hits: &hits)
            for h in hits { addDirIfValid(h) }
        }

        return dirs.map { dbDir in
            inspectAccount(app: app, dbDirPath: dbDir)
        }
    }

    private static func inspectAccount(app: WCWeChatApp, dbDirPath: String) -> WeChatAccount {
        let entries = listDirPOSIX(dbDirPath)
        let msgFiles = entries.filter { $0.hasPrefix("message_") && $0.hasSuffix(".sqlite") }

        var latest = Date.distantPast
        let tracked = entries.filter {
            $0.hasPrefix("WCDB_Contact.sqlite") || $0.hasPrefix("message_")
        }
        for name in tracked {
            let full = (dbDirPath as NSString).appendingPathComponent(name)
            var st = stat()
            if stat(full, &st) == 0 {
                let ts = TimeInterval(st.st_mtimespec.tv_sec) + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
                let d = Date(timeIntervalSince1970: ts)
                if d > latest { latest = d }
            }
        }
        if latest == .distantPast { latest = Date(timeIntervalSince1970: 0) }

        let url = URL(fileURLWithPath: dbDirPath)
        let parentName = url.lastPathComponent == "DB" ? url.deletingLastPathComponent().lastPathComponent : url.lastPathComponent

        return WeChatAccount(
            id: "\(app.containerPath)|\(dbDirPath)",
            appName: app.displayName,
            bundleID: app.bundleID,
            containerPath: app.containerPath,
            dbDirPath: dbDirPath,
            accountHash: parentName,
            lastModified: latest,
            messageFileCount: msgFiles.count
        )
    }

    private static func listDirPOSIX(_ path: String) -> [String] {
        guard let dir = opendir(path) else { return [] }
        defer { closedir(dir) }
        var out: [String] = []
        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
            }
            if name == "." || name == ".." || name.isEmpty { continue }
            out.append(name)
        }
        return out.sorted()
    }

    private static func walkAllPOSIX(dir: String, depth: Int, maxDepth: Int, budget: inout Int, hits: inout [String]) {
        guard depth <= maxDepth, budget > 0 else { return }
        guard let stream = opendir(dir) else { return }
        var subdirs: [String] = []
        while let entry = readdir(stream) {
            budget -= 1
            if budget <= 0 { break }
            let name = withUnsafePointer(to: entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
            }
            if name == "." || name == ".." || name.isEmpty { continue }
            if name == "WCDB_Contact.sqlite" {
                hits.append(dir)
            }
            let full = (dir as NSString).appendingPathComponent(name)
            var st = stat()
            if entry.pointee.d_type == DT_DIR {
                subdirs.append(full)
            } else if entry.pointee.d_type == DT_UNKNOWN, lstat(full, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR {
                subdirs.append(full)
            }
        }
        closedir(stream)
        for sub in subdirs {
            walkAllPOSIX(dir: sub, depth: depth + 1, maxDepth: maxDepth, budget: &budget, hits: &hits)
        }
    }

    static func scanIntoTempSnapshot(preferredAccountID: String? = nil) throws -> (tempDir: URL, account: WeChatAccount) {
        let build = osBuild()
        guard !isPatched(build) else {
            throw AppError.db("当前系统 \(build) 已修补 worse_query，无法访问微信容器")
        }
        let apps = WCWeChatApps()
        guard !apps.isEmpty else {
            throw AppError.db("没找到已安装的微信")
        }

        let targetID = preferredAccountID ?? UserDefaults.standard.string(forKey: selectedAccountKey)

        // Collect all accounts across all installed WeChat containers (keeping handles only during discovery/copy).
        var candidates: [(app: WCWeChatApp, account: WeChatAccount)] = []
        var notes: [String] = []
        var accessFailure: String?

        for app in apps {
            var method: NSString?
            let handle = WCGrantAccess(app.containerPath, &method)
            guard handle >= 0 else {
                accessFailure = method as String? ?? "未知原因"
                continue
            }
            defer { WCReleaseAccess(handle) }
            for acc in findAllAccounts(in: app, notes: &notes) {
                candidates.append((app, acc))
            }
        }

        candidates.sort { accountSort($0.account, $1.account) }

        guard let chosen = candidates.first(where: { $0.account.id == targetID }) ?? candidates.first else {
            if let accessFailure, candidates.isEmpty {
                throw AppError.db("打不开微信的容器（\(accessFailure)）。签名可能丢了 App Group，用 AltStore/SideStore/Impactor 重装")
            }
            let hint = notes.isEmpty ? "" : "（已探测：\(notes.joined(separator: " | "))）"
            throw AppError.db("在微信容器里没找到 WCDB_Contact.sqlite\(hint)")
        }

        // Re-grant access to the chosen container for copying.
        var method: NSString?
        let handle = WCGrantAccess(chosen.app.containerPath, &method)
        guard handle >= 0 else {
            throw AppError.db("打不开选中微信的容器（\(method ?? "未知原因")）")
        }
        defer { WCReleaseAccess(handle) }

        let dbDir = URL(fileURLWithPath: chosen.account.dbDirPath)
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("WeChatScan-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)

        let wantedPrefixes = ["WCDB_Contact.sqlite", "message_", "WCDB_Session.sqlite", "session", "OpenIMContact.sqlite"]
        let names = try fm.contentsOfDirectory(atPath: dbDir.path).filter { name in
            let lower = name.lowercased()
            let isDB = lower.hasSuffix(".sqlite") || lower.hasSuffix(".sqlite-wal") || lower.hasSuffix(".sqlite-shm")
                || lower.hasSuffix(".db") || lower.hasSuffix(".db-wal") || lower.hasSuffix(".db-shm")
            guard isDB else { return false }
            return wantedPrefixes.contains { name.hasPrefix($0) }
        }
        guard names.contains("WCDB_Contact.sqlite") else {
            try? fm.removeItem(at: tmp)
            throw AppError.db("DB 目录里缺 WCDB_Contact.sqlite")
        }
        for name in names {
            try fm.copyItem(at: dbDir.appendingPathComponent(name), to: tmp.appendingPathComponent(name))
        }
        UserDefaults.standard.set(chosen.account.id, forKey: selectedAccountKey)
        return (tmp, chosen.account)
    }

    /// Reads raw image bytes (.pic_hd / .pic / .pic_thum) for specific MesLocalIDs in a chat
    /// directly from WeChat's <accountDir>/Img/<chatMD5>/ folder without copying the whole Img tree.
    static func readChatImages(chatMD5: String,
                               localIDs: [Int64],
                               preferredAccountID: String? = nil) -> [Int64: Data] {
        guard !localIDs.isEmpty, !isPatched(osBuild()) else { return [:] }
        let apps = WCWeChatApps()
        guard !apps.isEmpty else { return [:] }
        let targetID = preferredAccountID ?? UserDefaults.standard.string(forKey: selectedAccountKey)

        var candidates: [(app: WCWeChatApp, account: WeChatAccount)] = []
        var notes: [String] = []
        for app in apps {
            let handle = WCGrantAccess(app.containerPath, nil)
            guard handle >= 0 else { continue }
            defer { WCReleaseAccess(handle) }
            for acc in findAllAccounts(in: app, notes: &notes) {
                candidates.append((app, acc))
            }
        }
        candidates.sort { accountSort($0.account, $1.account) }
        guard let chosen = candidates.first(where: { $0.account.id == targetID }) ?? candidates.first else {
            return [:]
        }

        let handle = WCGrantAccess(chosen.app.containerPath, nil)
        guard handle >= 0 else { return [:] }
        defer { WCReleaseAccess(handle) }

        let dbURL = URL(fileURLWithPath: chosen.account.dbDirPath)
        let accountDir = (dbURL.lastPathComponent == "DB") ? dbURL.deletingLastPathComponent() : dbURL
        let imgDir = accountDir.appendingPathComponent("Img/\(chatMD5.lowercased())", isDirectory: true)
        guard access(imgDir.path, R_OK) == 0 else { return [:] }

        var result: [Int64: Data] = [:]
        let suffixes = [".pic_hd", ".pic", ".pic_thum", ".jpg", ".heic"]
        for lid in localIDs {
            for ext in suffixes {
                let candidate = imgDir.appendingPathComponent("\(lid)\(ext)")
                if access(candidate.path, R_OK) == 0,
                   let attrs = try? FileManager.default.attributesOfItem(atPath: candidate.path),
                   let size = attrs[.size] as? Int, size > 64, size <= 15 * 1024 * 1024,
                   let data = try? Data(contentsOf: candidate) {
                    result[lid] = data
                    break
                }
            }
        }
        return result
    }
}
