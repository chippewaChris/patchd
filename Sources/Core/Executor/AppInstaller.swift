import Foundation
import Core

// MARK: - App Installer Protocol

/// The executor interface. Translates a typed UpdateAction into a subprocess call
/// and returns a structured result. All judgment about whether to call it is upstream.
///
/// Routing priority (checked via canHandle):
///   1. MDMExecutor           — isMDMManaged == true
///   2. InstallomatorExecutor — has a resolved Installomator label
///   3. BrewExecutor          — homebrew source
///   4. MASExecutor           — Mac App Store source
///   5. NpmExecutor           — npm global source
///   6. DirectDownloadExecutor — fallback
public protocol AppInstaller: Sendable {

    /// Returns true if this executor can handle the given action.
    func canHandle(_ action: UpdateAction) -> Bool

    /// Execute the update action and return a structured result.
    func install(_ action: UpdateAction) async throws -> InstallResult

    /// Display name for telemetry and logging.
    var executorIdentifier: String { get }
}

// MARK: - Install Result

/// The outcome of a single executor call.
/// Raw output is always retained for failure triage — never discarded.
public struct InstallResult: Sendable {
    public let action: UpdateAction
    public let success: Bool
    public let exitCode: Int
    public let installedVersion: String?
    public let duration: TimeInterval
    public let rawOutput: String
    public let completedAt: Date

    public init(
        action: UpdateAction,
        success: Bool,
        exitCode: Int,
        installedVersion: String? = nil,
        duration: TimeInterval,
        rawOutput: String,
        completedAt: Date = .now
    ) {
        self.action = action
        self.success = success
        self.exitCode = exitCode
        self.installedVersion = installedVersion
        self.duration = duration
        self.rawOutput = rawOutput
        self.completedAt = completedAt
    }

    public func asUpdateRecord(for software: SoftwareInventory) -> UpdateRecord {
        let outcome: UpdateOutcome
        if success, let version = installedVersion {
            outcome = .success(installedVersion: version)
        } else {
            outcome = .failure(exitCode: exitCode, cause: nil)
        }
        return UpdateRecord(
            software: software,
            attemptedVersion: installedVersion ?? "unknown",
            outcome: outcome,
            executorUsed: "executor",
            duration: duration,
            rawOutput: rawOutput
        )
    }
}

// MARK: - Executor Router

/// Routes UpdateActions to the appropriate executor.
/// The orchestrator calls this rather than individual executors directly.
public actor ExecutorRouter {

    private let executors: [any AppInstaller]

    public init(executors: [any AppInstaller]) {
        self.executors = executors
    }

    public func executor(for action: UpdateAction) -> (any AppInstaller)? {
        executors.first { $0.canHandle(action) }
    }

    public func install(_ action: UpdateAction) async throws -> InstallResult {
        guard let executor = executor(for: action) else {
            throw ExecutorError.noExecutorFound(action: action.displayName)
        }
        return try await executor.install(action)
    }
}

// MARK: - Executor Errors

public enum ExecutorError: Error, Sendable {
    case noExecutorFound(action: String)
    case installomatorNotFound(path: String)
    case processLaunchFailed(underlying: Error)
    case outputParsingFailed(raw: String)
    case teamIDMismatch(expected: String, found: String)
    case insufficientDisk(required: Int64, available: Int64)
}
