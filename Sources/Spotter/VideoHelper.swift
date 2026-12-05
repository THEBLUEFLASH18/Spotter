import CryptoKit
import Foundation

// The "Show me a video" feature leans on yt-dlp (https://github.com/yt-dlp/yt-dlp,
// The Unlicense; its release binaries are GPLv3+). Spotter never bundles it: it uses a
// copy the learner already has, or downloads the official one on request and checks it
// against the release's published SHA-256 before it is ever run.

/// A plain-language failure that can be shown to a learner as-is.
struct VideoError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
}

enum VideoHelper {

    // MARK: Locating

    /// Where the app keeps its own copy: ~/Library/Application Support/Spotter/bin/yt-dlp
    static var installedURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("Spotter", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("yt-dlp", isDirectory: false)
    }

    /// Finds a usable yt-dlp: the app's own copy first, then Homebrew/MacPorts/user
    /// locations. A GUI app's PATH is only the system directories, so the usual places
    /// are probed by full path. Returns nil when none exists.
    static func locate() -> URL? {
        firstExecutable(in: candidateLocations())
    }

    /// Every place `locate()` looks, in order.
    static func candidateLocations() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var list: [URL] = [
            installedURL,
            URL(fileURLWithPath: "/opt/homebrew/bin/yt-dlp"),
            URL(fileURLWithPath: "/usr/local/bin/yt-dlp"),
            URL(fileURLWithPath: "/opt/local/bin/yt-dlp"),
            home.appendingPathComponent(".local/bin/yt-dlp"),
            home.appendingPathComponent("bin/yt-dlp"),
        ]
        // pip --user installs: ~/Library/Python/3.x/bin/yt-dlp, newest Python first.
        let pythonRoot = home.appendingPathComponent("Library/Python", isDirectory: true)
        let versions = ((try? fm.contentsOfDirectory(atPath: pythonRoot.path)) ?? [])
            .filter { $0.hasPrefix("3.") }
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for version in versions {
            list.append(pythonRoot.appendingPathComponent(version).appendingPathComponent("bin/yt-dlp"))
        }
        return list
    }

    /// Pure apart from reading the file system: the first candidate that is an executable file.
    static func firstExecutable(in candidates: [URL]) -> URL? {
        let fm = FileManager.default
        for url in candidates {
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
               fm.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    // MARK: Installing

    static let releaseAssetName = "yt-dlp_macos"
    private static let releaseBase = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"
    /// Only used to show progress when the server does not say how big the file is.
    private static let approximateSize: Double = 37_500_000

    /// Downloads the official standalone macOS binary (asset "yt-dlp_macos") from the
    /// latest GitHub release of yt-dlp/yt-dlp, verifies it against that release's
    /// SHA2-256SUMS file, makes it executable, and moves it into place atomically.
    /// The file is never run here. Nothing partial is left behind on failure, and an
    /// existing copy is replaced only once the new one has verified.
    static func install(progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let sumsURL = URL(string: releaseBase + "SHA2-256SUMS"),
              let binaryURL = URL(string: releaseBase + releaseAssetName) else {
            throw VideoError(message: "Spotter couldn't work out where to download the video helper from.")
        }
        let fm = FileManager.default
        let destination = installedURL
        let directory = destination.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw VideoError(message: "Spotter couldn't create its helper folder in Application Support.")
        }
        removeStaleDownloads(in: directory)

        let staging = directory.appendingPathComponent(".yt-dlp-\(UUID().uuidString).part", isDirectory: false)
        var succeeded = false
        defer { if !succeeded { try? fm.removeItem(at: staging) } }

        progress(0)
        do {
            // 1. The published checksums (small text file).
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            configuration.timeoutIntervalForResource = 600
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

            let plain = URLSession(configuration: configuration)
            defer { plain.finishTasksAndInvalidate() }
            let (sumsData, sumsResponse) = try await plain.data(from: sumsURL)
            guard (sumsResponse as? HTTPURLResponse)?.statusCode == 200, sumsData.count < 1_000_000 else {
                throw VideoError(message: "Spotter couldn't get the checksum list for the video helper from GitHub. Try again in a little while.")
            }
            guard let expected = expectedDigest(for: releaseAssetName,
                                                inSums: String(decoding: sumsData, as: UTF8.self)) else {
                throw VideoError(message: "The video helper's release has no checksum for the macOS download, so Spotter did not install it.")
            }

            // 2. The binary, streamed to disk next to its final home.
            let delegate = DownloadDelegate(destination: staging, expectedSize: approximateSize, progress: progress)
            let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let task = session.downloadTask(with: URLRequest(url: binaryURL))
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    delegate.begin(continuation)
                    task.resume()
                }
            } onCancel: {
                task.cancel()
            }
            try Task.checkCancellation()

            // 3. Verify before anything else touches it.
            let actual: String
            do {
                actual = try sha256Hex(ofFileAt: staging)
            } catch {
                throw VideoError(message: "Spotter couldn't read the video helper it just downloaded.")
            }
            guard actual == expected else {
                throw VideoError(message: "The downloaded video helper didn't match its published checksum, so Spotter threw it away. Try again.")
            }

            // 4. Executable, then swapped in with a single rename.
            do {
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staging.path)
            } catch {
                throw VideoError(message: "Spotter couldn't make the video helper runnable.")
            }
            guard rename(staging.path, destination.path) == 0 else {
                throw VideoError(message: "Spotter couldn't move the video helper into its folder.")
            }
            succeeded = true
            progress(1)
            return destination
        } catch let error as VideoError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            throw VideoError(message: "Spotter couldn't download the video helper. Check your internet connection and try again.")
        } catch {
            throw VideoError(message: "Spotter couldn't install the video helper.")
        }
    }

    private static func removeStaleDownloads(in directory: URL) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        where name.hasPrefix(".yt-dlp-") && name.hasSuffix(".part") {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    // MARK: Checksums

    /// Pure: finds the expected hex digest for a file name in the text of a
    /// SHA2-256SUMS file ("<hex>  <name>" or "<hex> *<name>" per line). nil if absent
    /// or if the digest is not 64 hex characters.
    static func expectedDigest(for fileName: String, inSums text: String) -> String? {
        for rawLine in text.split(whereSeparator: { $0.isNewline }) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let gap = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else { continue }
            let hex = line[..<gap]
            var name = line[gap...].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            guard name == fileName else { continue }
            guard hex.utf8.count == 64, hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            return hex.lowercased()
        }
        return nil
    }

    /// Pure: lowercase hex SHA-256 of data.
    static func sha256Hex(_ data: Data) -> String {
        hex(SHA256.hash(data: data))
    }

    /// Lowercase hex SHA-256 of a file, read in chunks so a 35 MB download is never held in memory.
    static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hex(hasher.finalize())
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(digits[Int(byte >> 4)])
            bytes.append(digits[Int(byte & 0x0f)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: Running

    /// Runs "<helper> --version" (short timeout) and returns the version string, or nil.
    static func version(of helper: URL) async -> String? {
        guard let result = try? await run(helper, ["--version"], timeout: 15), result.status == 0 else { return nil }
        let text = String(decoding: result.stdout, as: UTF8.self)
        let first = text.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? ""
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.count > 64 ? nil : trimmed
    }

    /// Runs the helper with arguments, never through a shell, with a timeout; returns
    /// (exit status, stdout, stderr). Kills the process on timeout or Task cancellation.
    static func run(_ helper: URL, _ arguments: [String], timeout: TimeInterval) async throws -> (status: Int32, stdout: Data, stderr: String) {
        try Task.checkCancellation()
        let job = ProcessJob(helper: helper, arguments: arguments, timeout: timeout)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessJob.Output, Error>) in
                job.start(continuation)
            }
        } onCancel: {
            job.cancel()
        }
    }
}

// MARK: - Download plumbing

/// Receives the binary download: reports progress and moves the finished file to its
/// staging path before URLSession deletes its temporary copy.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let expectedSize: Double
    private let progress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var failure: Error?
    private var delivered = false

    init(destination: URL, expectedSize: Double, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.expectedSize = expectedSize
        self.progress = progress
    }

    func begin(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let total = totalBytesExpectedToWrite > 0 ? Double(totalBytesExpectedToWrite) : expectedSize
        // Hold a little back: the checksum and the move still have to happen.
        progress(min(0.97, max(0, Double(totalBytesWritten) / total * 0.97)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        var problem: Error?
        if (downloadTask.response as? HTTPURLResponse)?.statusCode != 200 {
            problem = VideoError(message: "GitHub didn't hand over the video helper. Try again in a little while.")
        } else {
            do {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: location, to: destination)
            } catch {
                problem = VideoError(message: "Spotter couldn't save the video helper to its folder.")
            }
        }
        lock.lock()
        if let problem { failure = problem } else { delivered = true }
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        let problem = failure
        let ok = delivered
        lock.unlock()
        guard let pending else { return }
        if let problem {
            pending.resume(throwing: problem)
        } else if let error {
            pending.resume(throwing: error)
        } else if ok {
            pending.resume()
        } else {
            pending.resume(throwing: VideoError(message: "The video helper download ended early. Try again."))
        }
    }
}

// MARK: - Process plumbing

/// One run of the helper. Both pipes are drained as data arrives, so a chatty child can
/// never block on a full pipe; the continuation is resumed exactly once.
private final class ProcessJob: @unchecked Sendable {
    typealias Output = (status: Int32, stdout: Data, stderr: String)

    /// Far more than a search or a version check ever prints; a guard against runaway output.
    private static let outputCap = 64 * 1024 * 1024

    private let process = Process()
    private let outPipe = Pipe()
    private let errPipe = Pipe()
    private let timeout: TimeInterval
    private let lock = NSLock()

    private var continuation: CheckedContinuation<Output, Error>?
    private var out = Data()
    private var err = Data()
    private var outDone = false
    private var errDone = false
    private var exitStatus: Int32?
    private var launched = false
    private var finished = false
    private var timedOut = false
    private var cancelled = false

    init(helper: URL, arguments: [String], timeout: TimeInterval) {
        self.timeout = max(1, timeout)
        process.executableURL = helper
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.currentDirectoryURL = FileManager.default.temporaryDirectory

        // A GUI app gets a bare PATH. Add the usual tool directories so the helper can
        // find an optional JavaScript runtime (deno) if the learner has one.
        var environment = ProcessInfo.processInfo.environment
        let extra = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
        let existing = (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        environment["PATH"] = (existing + extra.filter { !existing.contains($0) }).joined(separator: ":")
        process.environment = environment
    }

    func start(_ continuation: CheckedContinuation<Output, Error>) {
        lock.lock()
        if cancelled {
            finished = true
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        lock.unlock()

        outPipe.fileHandleForReading.readabilityHandler = { [self] handle in drain(handle, isOut: true) }
        errPipe.fileHandleForReading.readabilityHandler = { [self] handle in drain(handle, isOut: false) }
        process.terminationHandler = { [self] finishedProcess in exited(finishedProcess.terminationStatus) }

        do {
            try process.run()
        } catch {
            finish(launchFailure: VideoError(message: "Spotter couldn't start its video helper. Reinstalling the helper may fix this."))
            return
        }

        lock.lock()
        launched = true
        let stopNow = cancelled
        lock.unlock()
        if stopNow { stop() }

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let alreadyDone = self.finished
            if !alreadyDone { self.timedOut = true }
            self.lock.unlock()
            if !alreadyDone { self.stop() }
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let running = launched && !finished
        lock.unlock()
        if running { stop() }
    }

    /// Polite first, then firm.
    private func stop() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [process] in
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    private func drain(_ handle: FileHandle, isOut: Bool) {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        let count = buffer.withUnsafeMutableBytes { read(handle.fileDescriptor, $0.baseAddress, $0.count) }
        if count > 0 {
            lock.lock()
            if isOut {
                if out.count < Self.outputCap { out.append(contentsOf: buffer[0..<count]) }
            } else if err.count < 1_048_576 {
                err.append(contentsOf: buffer[0..<count])
            }
            lock.unlock()
            return
        }
        if count < 0, errno == EINTR || errno == EAGAIN { return }
        handle.readabilityHandler = nil
        lock.lock()
        if isOut { outDone = true } else { errDone = true }
        let ready = exitStatus != nil && outDone && errDone
        lock.unlock()
        if ready { finish() }
    }

    private func exited(_ status: Int32) {
        lock.lock()
        exitStatus = status
        let ready = outDone && errDone
        lock.unlock()
        if ready {
            finish()
        } else {
            // A grandchild may still hold the pipes open; do not wait on it for ever.
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { [self] in finish() }
        }
    }

    private func finish(launchFailure: Error? = nil) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let pending = continuation
        continuation = nil
        let status = exitStatus ?? -1
        let stdout = out
        let stderr = String(decoding: err, as: UTF8.self)
        let wasCancelled = cancelled
        let wasTimedOut = timedOut
        lock.unlock()

        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        process.terminationHandler = nil

        guard let pending else { return }
        if let launchFailure {
            pending.resume(throwing: launchFailure)
        } else if wasCancelled {
            pending.resume(throwing: CancellationError())
        } else if wasTimedOut {
            pending.resume(throwing: VideoError(message: "YouTube took too long to answer. Check your connection and try again."))
        } else {
            pending.resume(returning: (status: status, stdout: stdout, stderr: stderr))
        }
    }
}
