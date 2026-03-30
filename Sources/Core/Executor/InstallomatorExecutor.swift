import Foundation
import Core

// MARK: - Installomator Executor

/// Wraps Installomator for both assessment (DEBUG=2) and execution (DEBUG=0).
///
/// Key behavioral facts derived from Installomator source (v10.9beta):
///   - DEBUG != 0 forces LOGGING=DEBUG unconditionally — LOGGING overrides are ignored
///   - DEBUG=1: downloads to script dir, does NOT check version, does NOT install
///   - DEBUG=2: downloads to temp dir, checks version, checks blocking procs, does NOT install
///   - DEBUG=0: full production run — downloads, verifies, installs
///   - NOTIFY=silent works independently of DEBUG/LOGGING
///   - "Installed X, version Y" (REQ) only fires post-install — not available during assessment
///   - Installed version: INFO "found app at PATH, version X"
///   - Available version: DEBUG "appNewVersion=X"
///   - REQ level = levels[4], highest priority, always emits regardless of LOGGING setting
public actor InstallomatorExecutor: AppInstaller {

    public let executorIdentifier = "installomator"

    private let installomatorPath: String
    private let parser = InstallomatorOutputParser()

    public init(installomatorPath: String = "/usr/local/Installomator/Installomator.sh") {
        self.installomatorPath = installomatorPath
    }

    // MARK: - AppInstaller

    public func canHandle(_ action: UpdateAction) -> Bool {
        if case .installomator = action { return true }
        return false
    }

    public func install(_ action: UpdateAction) async throws -> InstallResult {
        guard case .installomator(let label, let options) = action else {
            throw ExecutorError.noExecutorFound(action: action.displayName)
        }
        return try await execute(label: label, options: options, action: action)
    }

    // MARK: - Assessment (DEBUG=2)

    /// Run Installomator in assessment mode.
    /// Does not modify system state. Returns version delta and blocking process info.
    public func assess(label: String) async throws -> AssessmentResult {
        let args = [label] + InstallomatorOptions.assessmentArguments()
        let (output, exitCode) = try await runInstallomator(args: args)
        return try parser.parseAssessment(output: output, exitCode: exitCode, label: label)
    }

    // MARK: - Execution (DEBUG=0)

    private func execute(
        label: String,
        options: InstallomatorOptions,
        action: UpdateAction
    ) async throws -> InstallResult {
        let args = [label] + options.asArguments()
        let start = Date()
        let (output, exitCode) = try await runInstallomator(args: args)
        let duration = Date().timeIntervalSince(start)

        let success = exitCode == 0
        let installedVersion = success ? parser.extractInstalledVersion(from: output) : nil

        return InstallResult(
            action: action,
            success: success,
            exitCode: exitCode,
            installedVersion: installedVersion,
            duration: duration,
            rawOutput: output
        )
    }

    // MARK: - Process Runner

    private func runInstallomator(args: [String]) async throws -> (output: String, exitCode: Int) {
        guard FileManager.default.fileExists(atPath: installomatorPath) else {
            throw ExecutorError.installomatorNotFound(path: installomatorPath)
        }

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: installomatorPath)
            process.arguments = args

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            process.terminationHandler = { proc in
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                continuation.resume(returning: (output, Int(proc.terminationStatus)))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: ExecutorError.processLaunchFailed(underlying: error))
            }
        }
    }
}

// MARK: - Assessment Result

public struct AssessmentResult: Sendable {
    public let label: String
    public let installedVersion: String?
    public let availableVersion: String?
    public let installedAppPath: URL?
    public let blockingProcesses: [String]
    public let exitCode: Int

    /// True if an update is available (versions differ and both are known).
    public var updateAvailable: Bool {
        guard let installed = installedVersion,
              let available = availableVersion else { return false }
        return installed != available
    }

    /// True if the app is not installed on this machine.
    public var notInstalled: Bool {
        installedVersion == nil && installedAppPath == nil
    }
}

// MARK: - Output Parser

/// Parses Installomator's DEBUG-level log output.
///
/// Because DEBUG != 0 forces LOGGING=DEBUG unconditionally, the parser
/// targets specific known patterns and discards everything else.
/// It does not attempt to parse the full DEBUG stream generically.
public struct InstallomatorOutputParser: Sendable {

    // MARK: - Patterns
    //
    // Source: Installomator.sh v10.9beta
    //
    // Installed version — getAppVersion(), INFO level:
    //   {ts} : INFO  : {label} : found app at {path}, version {ver}, on versionKey {key}
    //
    // Available version — label variable assignment, DEBUG level:
    //   {ts} : DEBUG : {label} : appNewVersion={ver}
    //
    // Blocking process — checkRunningProcesses(), INFO level:
    //   {ts} : INFO  : {label} : found blocking process {name}
    //
    // Exit — cleanupAndExit(), REQ level (always emits):
    //   {ts} : REQ   : {label} : ################## End Installomator, exit code {N}
    //
    // Post-install version confirmation — finalizeApp(), REQ level:
    //   {ts} : REQ   : {label} : Installed {name}, version {ver}
    //   NOTE: This only fires after a successful DEBUG=0 install, never during DEBUG=2.

    private static let installedVersionRegex = /found app at (.+), version ([0-9][0-9.]*)/
    private static let availableVersionRegex = /appNewVersion=([0-9][0-9.]*)/
    private static let blockingProcessRegex  = /found blocking process (.+)/
    private static let exitCodeRegex         = /End Installomator, exit code (\d+)/
    private static let postInstallRegex      = /Installed .+, version ([0-9][0-9.]*)/

    // MARK: - Parse Assessment Output (DEBUG=2)

    public func parseAssessment(
        output: String,
        exitCode: Int,
        label: String
    ) throws -> AssessmentResult {
        var installedVersion: String?
        var installedAppPath: URL?
        var availableVersion: String?
        var blockingProcesses: [String] = []
        var parsedExitCode: Int = exitCode

        for line in output.components(separatedBy: .newlines) {
            if let match = line.firstMatch(of: Self.installedVersionRegex) {
                installedAppPath = URL(fileURLWithPath: String(match.1).trimmingCharacters(in: .whitespaces))
                installedVersion = String(match.2)
            } else if let match = line.firstMatch(of: Self.availableVersionRegex) {
                availableVersion = String(match.1)
            } else if let match = line.firstMatch(of: Self.blockingProcessRegex) {
                blockingProcesses.append(String(match.1).trimmingCharacters(in: .whitespaces))
            } else if let match = line.firstMatch(of: Self.exitCodeRegex) {
                parsedExitCode = Int(match.1) ?? exitCode
            }
        }

        return AssessmentResult(
            label: label,
            installedVersion: installedVersion,
            availableVersion: availableVersion,
            installedAppPath: installedAppPath,
            blockingProcesses: blockingProcesses,
            exitCode: parsedExitCode
        )
    }

    // MARK: - Extract Post-Install Version (DEBUG=0)

    /// Extracts the installed version from a successful DEBUG=0 run.
    /// Targets the REQ-level "Installed X, version Y" line from finalizeApp().
    public func extractInstalledVersion(from output: String) -> String? {
        for line in output.components(separatedBy: .newlines) {
            if let match = line.firstMatch(of: Self.postInstallRegex) {
                return String(match.1)
            }
        }
        return nil
    }
}
