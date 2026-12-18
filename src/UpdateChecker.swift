import Foundation
import Security

/// A GitHub release, pared down to what installing an update needs.
struct GitHubRelease {
    /// The version from the tag, without the leading "v".
    let version: String
    let tag: String
    /// The release page on github.com.
    let pageURL: URL
    /// The first .zip asset of the release, if it has one on GitHub's own servers.
    let archiveURL: URL?
}

/// The newest release of the repository and the version comparison — no AppKit, covered by tests.
enum UpdateChecker {
    /// The repository the updates come from.
    static let repo = "korovkin37-stack/ShitfSwitch"
    /// The identifier build.sh pins into the signature. macOS keeps the Input Monitoring permission
    /// against it, and an update has to meet it too before it is allowed to replace the app.
    static let signingIdentifier = "com.vinnineo.ShiftSwitch"

    /// GitHub's own pages and downloads; a response that points anywhere else is not followed.
    private static let githubHosts: Set<String> = ["github.com", "objects.githubusercontent.com"]

    /// The version the running app reports.
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Asks GitHub for the newest release of the repository. Blocks the calling thread until
    /// the request settles; the menu runs it off the main thread, and the completion handler
    /// runs on a background queue, so waiting here cannot deadlock.
    static func latestRelease() throws -> GitHubRelease {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30

        let semaphore = DispatchSemaphore(value: 0)
        var fetched: Result<(Data, URLResponse), Error>?
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                fetched = .failure(error)
            } else if let data, let response {
                fetched = .success((data, response))
            } else {
                fetched = .failure(UpdateError.requestFailed(-1))
            }
            semaphore.signal()
        }.resume()
        semaphore.wait()

        // The closure always assigns before it signals, so `fetched` is set by the time wait() returns.
        guard let fetched else { throw UpdateError.requestFailed(-1) }
        let (data, response) = try fetched.get()
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UpdateError.requestFailed((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try parseRelease(data)
    }

    /// True when `candidate` is newer than `current`: components compare as numbers, so 1.0.10
    /// is newer than 1.0.9. A missing component counts as 0.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let left = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let right = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let x = index < left.count ? left[index] : 0
            let y = index < right.count ? right[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    static func parseRelease(_ data: Data) throws -> GitHubRelease {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            throw UpdateError.badPayload
        }
        let archiveURL = (json["assets"] as? [[String: Any]])?
            .compactMap { asset -> URL? in
                guard (asset["name"] as? String)?.hasSuffix(".zip") == true else { return nil }
                return trustedURL(asset["browser_download_url"] as? String)
            }
            .first
        return GitHubRelease(
            version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag,
            tag: tag,
            pageURL: trustedURL(json["html_url"] as? String) ?? URL(string: "https://github.com/\(repo)/releases")!,
            archiveURL: archiveURL
        )
    }

    /// An https URL on GitHub's own servers, or nil for anything else.
    static func trustedURL(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme == "https",
              let host = url.host?.lowercased() else { return nil }
        return githubHosts.contains(host) ? url : nil
    }
}

enum UpdateError: LocalizedError {
    case requestFailed(Int)
    case badPayload

    var errorDescription: String? {
        switch self {
        case .requestFailed(let code): "GitHub вернул код \(code)"
        case .badPayload: "В ответе GitHub не оказалось тега релиза"
        }
    }
}

/// Downloads a release archive and swaps the bundles. The caller relaunches the new copy.
enum UpdateInstaller {
    enum InstallError: LocalizedError {
        case noArchive
        case invalidSignature
        case extractionFailed(Int32)
        case noAppInArchive
        case notAnAppBundle

        var errorDescription: String? {
            switch self {
            case .noArchive: "У релиза нет zip-архива"
            case .invalidSignature: "Скачанная сборка не прошла проверку подписи — архив повреждён или это не ShiftSwitch"
            case .extractionFailed(let code): "Распаковка вернула код \(code)"
            case .noAppInArchive: "В архиве не оказалось ShiftSwitch.app"
            case .notAnAppBundle: "Приложение запущено не из пакета .app — обновить его на месте нельзя"
            }
        }
    }

    /// What the previous version is called while the new one proves it can start.
    static let backupName = "ShiftSwitch-previous.app"
    /// Hidden folders, next to the app, that hold the previous version during an update.
    private static let stagingPrefix = ".ShiftSwitch-update-"

    /// Downloads the release archive and swaps the bundle at `app` for the ShiftSwitch.app inside.
    /// Nothing installed is touched until the download, the extraction and the signature check
    /// have all succeeded. Returns the path of the previous version, kept hidden next to the new
    /// one for `relaunchScript` to throw away or put back. The running process keeps its inode,
    /// so the old bundle can be moved away underneath it.
    static func install(_ release: GitHubRelease, replacing app: URL = Bundle.main.bundleURL) throws -> URL {
        guard app.pathExtension == "app" else { throw InstallError.notAnAppBundle }
        guard let archiveURL = release.archiveURL else { throw InstallError.noArchive }
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("ShiftSwitch-update-\(UUID().uuidString)")
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        let archive = temp.appendingPathComponent("archive.zip")
        try Data(contentsOf: archiveURL).write(to: archive)
        let newApp = try extract(archive, to: temp)
        guard carriesValidSignature(newApp) else { throw InstallError.invalidSignature }

        // The swap is a pair of renames on the app's own volume, so it cannot stop halfway.
        // Everything before it can fail without the installed app noticing.
        let parent = app.deletingLastPathComponent()
        try removeLeftoverStaging(in: parent)
        let staging = parent.appendingPathComponent(stagingPrefix + UUID().uuidString, isDirectory: true)
        let incoming = staging.appendingPathComponent(app.lastPathComponent, isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            try fm.copyItem(at: newApp, to: incoming)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        let backup = staging.appendingPathComponent(backupName, isDirectory: true)
        do {
            try fm.moveItem(at: app, to: backup)
            try fm.moveItem(at: incoming, to: app)
        } catch {
            if fm.fileExists(atPath: backup.path) { try? fm.moveItem(at: backup, to: app) }
            try? fm.removeItem(at: staging)
            throw error
        }
        return backup
    }

    /// True when the bundle carries an intact signature for the app's identifier — the same
    /// requirement macOS keeps the Input Monitoring permission against. It proves the archive was
    /// not damaged or altered after signing, and that the update keeps the app's identity. Who
    /// signed it remains a matter of trust in the GitHub account, since the signature is ad-hoc.
    static func carriesValidSignature(_ bundle: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, SecCSFlags(), &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(UpdateChecker.signingIdentifier)\"" as CFString, SecCSFlags(), &requirement) == errSecSuccess,
              let requirement
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private static func extract(_ archive: URL, to directory: URL) throws -> URL {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", archive.path, directory.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw InstallError.extractionFailed(ditto.terminationStatus) }

        let newApp = directory.appendingPathComponent("ShiftSwitch.app")
        guard FileManager.default.fileExists(atPath: newApp.path) else { throw InstallError.noAppInArchive }
        return newApp
    }

    /// What an earlier update left behind when the app was killed in the middle of the swap.
    private static func removeLeftoverStaging(in parent: URL) throws {
        let fm = FileManager.default
        for name in try fm.contentsOfDirectory(atPath: parent.path) where name.hasPrefix(stagingPrefix) {
            try fm.removeItem(at: parent.appendingPathComponent(name))
        }
    }

    /// A shell script that outlives the app. It waits for the old instance to exit, opens the new
    /// one, and puts the previous version back if the new one does not come up — or starts and
    /// dies within a few seconds.
    static func relaunchScript(app: URL, backup: URL) throws -> String {
        let staging = backup.deletingLastPathComponent()
        guard app.pathExtension == "app", backup.lastPathComponent == backupName,
              staging.lastPathComponent.hasPrefix(stagingPrefix) else {
            throw InstallError.notAnAppBundle
        }
        func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return """
        APP=\(quoted(app.path))
        BACKUP=\(quoted(backup.path))
        STAGING=\(quoted(staging.path))
        running() { /usr/bin/pgrep -x ShiftSwitch >/dev/null 2>&1; }
        restore() {
            /bin/rm -rf "$APP"
            /bin/mv "$BACKUP" "$APP"
            /bin/rm -rf "$STAGING"
            /usr/bin/open "$APP"
        }
        i=0
        while running && [ "$i" -lt 15 ]; do sleep 1; i=$((i + 1)); done
        /usr/bin/open "$APP" || { restore; exit 1; }
        i=0
        while ! running && [ "$i" -lt 15 ]; do sleep 1; i=$((i + 1)); done
        sleep 5
        if running; then /bin/rm -rf "$STAGING"; else restore; fi
        """
    }
}
