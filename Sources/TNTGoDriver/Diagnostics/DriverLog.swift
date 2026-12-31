// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import TNTGoCore

struct LogStorageSnapshot: Equatable, Sendable {
    let currentBytes: UInt64
    let archivedBytes: UInt64
    let maxFileBytes: UInt64
    let maxTotalBytes: UInt64

    var totalBytes: UInt64 { currentBytes + archivedBytes }
    var maxBytes: UInt64 { maxTotalBytes }
}

/// Bounded, local-only diagnostic logger.
///
/// Ordinary lifecycle, error and gesture-summary records are always kept so a
/// problem can be diagnosed after the fact. High-frequency trace records and
/// raw HID reports are opt-in for the current session only. The log directory
/// is private to the user, and `driver.log` plus one archived copy are capped
/// at 2.5 MB each (5 MB total) and rotated while the app is running.
final class DriverLog {
    static let shared = DriverLog()

    static let maxFileBytes: UInt64 = 2_500_000
    static let maxTotalBytes: UInt64 = 5_000_000

    let directoryURL: URL
    let fileURL: URL
    let archivedFileURL: URL

    private let queue = DispatchQueue(label: "com.tntgo.driver.log")
    private let stateLock = NSLock()
    private var diagnosticsSessionEnabled = false
    private var rawSessionEnabled = false
    private let diagnosticsEnvironmentEnabled: Bool
    private let rawEnvironmentEnabled: Bool
    private let stderrEnabled: Bool

    private var formatter: ISO8601DateFormatter
    private var handle: FileHandle?
    private var currentBytes: UInt64 = 0
    private var archivedBytes: UInt64 = 0
    private var writeFailureReported = false

    private init() {
        let logs = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("TNTGoDriver", isDirectory: true)
        directoryURL = logs
        fileURL = logs.appendingPathComponent("driver.log")
        archivedFileURL = logs.appendingPathComponent("driver.old.log")

        let environment = ProcessInfo.processInfo.environment
        let legacyEnvironment = environment["TNTGO_DEBUG_REPORTS"] == "1"
        diagnosticsEnvironmentEnabled = legacyEnvironment || environment["TNTGO_DIAGNOSTICS"] == "1"
        rawEnvironmentEnabled = legacyEnvironment || environment["TNTGO_RAW_HID_REPORTS"] == "1"
        stderrEnabled = environment["TNTGO_LOG_STDERR"] == "1"

        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter = dateFormatter

        prepareStorage()
    }

    // MARK: - Session diagnostics switches

    /// Detailed trace logging (pointer delta, scroll deltas, ignored inputs).
    /// Environment override: `TNTGO_DIAGNOSTICS=1` (or legacy `TNTGO_DEBUG_REPORTS=1`).
    var diagnosticsEnabled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return diagnosticsSessionEnabled || diagnosticsEnvironmentEnabled
    }

    /// Raw HID report logging, filtered and redacted by `HIDLogPolicy`.
    /// Environment override: `TNTGO_RAW_HID_REPORTS=1` (or legacy `TNTGO_DEBUG_REPORTS=1`).
    var rawReportsEnabled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return rawSessionEnabled || rawEnvironmentEnabled
    }

    var isDiagnosticsForcedByEnvironment: Bool { diagnosticsEnvironmentEnabled }
    var isRawReportsForcedByEnvironment: Bool { rawEnvironmentEnabled }

    func setDiagnosticsEnabled(_ enabled: Bool) {
        stateLock.lock()
        diagnosticsSessionEnabled = enabled
        stateLock.unlock()
    }

    func setRawReportsEnabled(_ enabled: Bool) {
        stateLock.lock()
        rawSessionEnabled = enabled
        stateLock.unlock()
    }

    // MARK: - Logging

    func info(_ message: String) {
        enqueue(level: "INFO", message: message)
    }

    func error(_ message: String) {
        enqueue(level: "ERROR", message: message)
    }

    func debug(_ message: @autoclosure () -> String) {
        guard diagnosticsEnabled else { return }
        enqueue(level: "DEBUG", message: message())
    }

    func rawReport(_ entry: HIDRawLogEntry) {
        guard rawReportsEnabled else { return }
        let message: String
        if entry.malformed {
            message = "reportID=\(entry.reportID) len=\(entry.originalLength) malformed"
        } else if entry.redacted {
            message = "reportID=\(entry.reportID) len=\(entry.tokens.count) redacted bytes=[\(entry.byteString)]"
        } else {
            message = "reportID=\(entry.reportID) len=\(entry.tokens.count) bytes=[\(entry.byteString)]"
        }
        enqueue(level: "RAW", message: message)
    }

    private func enqueue(level: String, message: String) {
        let timestamp = Date()
        queue.async { [weak self] in
            self?.append(level: level, message: message, timestamp: timestamp)
        }
    }

    private func append(level: String, message: String, timestamp: Date) {
        let line = "\(formatter.string(from: timestamp)) \(level) \(message)\n"
        let data = Data(line.utf8)
        if stderrEnabled {
            FileHandle.standardError.write(data)
        }
        do {
            try appendData(data)
        } catch {
            if !writeFailureReported {
                writeFailureReported = true
                fputs("TNTGoDriver: log write failed: \(error.localizedDescription)\n", stderr)
            }
        }
    }

    // MARK: - Storage

    func snapshot() -> LogStorageSnapshot {
        queue.sync {
            LogStorageSnapshot(
                currentBytes: currentBytes,
                archivedBytes: archivedBytes,
                maxFileBytes: Self.maxFileBytes,
                maxTotalBytes: Self.maxTotalBytes
            )
        }
    }

    /// Clears current and archived driver logs. Queued writes run first, so
    /// the clear cannot be undone by an earlier write.
    func clear(completion: (() -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            self.closeHandle()
            let manager = FileManager.default
            try? manager.removeItem(at: self.archivedFileURL)
            if manager.fileExists(atPath: self.fileURL.path) {
                try? manager.removeItem(at: self.fileURL)
            }
            _ = manager.createFile(
                atPath: self.fileURL.path,
                contents: nil,
                attributes: [.posixPermissions: 0o600]
            )
            self.currentBytes = 0
            self.archivedBytes = 0
            DispatchQueue.main.async { completion?() }
        }
    }

    private func prepareStorage() {
        let manager = FileManager.default
        try? manager.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directoryURL.path)

        // Remove leftovers from deleted development probes; selftest.log is
        // managed by DriverSelfTest and intentionally kept.
        for name in ["gesture-probe.log", "stream-probe.log"] {
            try? manager.removeItem(at: directoryURL.appendingPathComponent(name))
        }

        // Trim logs left by older unbounded builds before the first append.
        if let size = fileSize(fileURL), size > Self.maxFileBytes {
            trimToTail(fileURL, maxBytes: Self.maxFileBytes)
        }
        if let archivedSize = fileSize(archivedFileURL), archivedSize > Self.maxFileBytes {
            try? manager.removeItem(at: archivedFileURL)
        }
        if !manager.fileExists(atPath: fileURL.path) {
            _ = manager.createFile(
                atPath: fileURL.path,
                contents: nil,
                attributes: [.posixPermissions: 0o600]
            )
        }
        securePermissions(of: fileURL)
        securePermissions(of: archivedFileURL)
        currentBytes = fileSize(fileURL) ?? 0
        archivedBytes = fileSize(archivedFileURL) ?? 0
    }

    private func appendData(_ data: Data) throws {
        if currentBytes + UInt64(data.count) > Self.maxFileBytes {
            try rotate()
        }
        try ensureHandle()
        guard let handle else { throw CocoaError(.fileWriteUnknown) }
        try handle.write(contentsOf: data)
        currentBytes += UInt64(data.count)
    }

    private func ensureHandle() throws {
        if handle != nil { return }
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            guard FileManager.default.createFile(
                atPath: fileURL.path,
                contents: nil,
                attributes: [.posixPermissions: 0o600]
            ) else {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        securePermissions(of: fileURL)
        let newHandle = try FileHandle(forWritingTo: fileURL)
        _ = try newHandle.seekToEnd()
        handle = newHandle
        currentBytes = fileSize(fileURL) ?? currentBytes
    }

    private func rotate() throws {
        closeHandle()
        let manager = FileManager.default
        try? manager.removeItem(at: archivedFileURL)
        if manager.fileExists(atPath: fileURL.path) {
            try manager.moveItem(at: fileURL, to: archivedFileURL)
            securePermissions(of: archivedFileURL)
            archivedBytes = fileSize(archivedFileURL) ?? 0
        } else {
            archivedBytes = 0
        }
        guard manager.createFile(
            atPath: fileURL.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        currentBytes = 0
        try ensureHandle()
    }

    private func closeHandle() {
        try? handle?.close()
        handle = nil
    }

    private func securePermissions(of url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func fileSize(_ url: URL) -> UInt64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return nil }
        return size.uint64Value
    }

    private func trimToTail(_ url: URL, maxBytes: UInt64) {
        guard let data = try? Data(contentsOf: url), UInt64(data.count) > maxBytes else { return }
        let start = data.count - Int(maxBytes)
        let tail: Data
        if let newline = data[start...].firstIndex(of: 0x0A) {
            let afterNewline = data.index(after: newline)
            tail = afterNewline < data.endIndex ? Data(data[afterNewline...]) : Data()
        } else {
            tail = Data(data[start...])
        }
        try? tail.write(to: url, options: .atomic)
        securePermissions(of: url)
    }
}
