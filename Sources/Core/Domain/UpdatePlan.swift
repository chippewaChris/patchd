import Foundation

// MARK: - Update Plan

/// The output of the reasoning engine.
/// Typed, ordered, with explicit deferrals and reasoning.
/// The executor layer receives this — never raw LLM output.
public struct UpdatePlan: Sendable {
    public let actions: [UpdateAction]
    public let deferredUpdates: [DeferredUpdate]
    public let estimatedDurationSeconds: Int
    public let requiresReboot: Bool
    public let riskAssessment: RiskLevel
    public let userMessage: String?         // natural language summary for notification

    public var isEmpty: Bool { actions.isEmpty }

    public init(
        actions: [UpdateAction],
        deferredUpdates: [DeferredUpdate] = [],
        estimatedDurationSeconds: Int,
        requiresReboot: Bool,
        riskAssessment: RiskLevel,
        userMessage: String? = nil
    ) {
        self.actions = actions
        self.deferredUpdates = deferredUpdates
        self.estimatedDurationSeconds = estimatedDurationSeconds
        self.requiresReboot = requiresReboot
        self.riskAssessment = riskAssessment
        self.userMessage = userMessage
    }
}

// MARK: - Update Action

/// A single typed update operation.
/// All executor routing decisions are based on this type — no string matching.
public enum UpdateAction: Sendable, Codable {
    case installomator(label: String, options: InstallomatorOptions)
    case brew(formula: String, cask: Bool)
    case macAppStore(appID: Int, appName: String)
    case npmGlobal(package: String, targetVersion: String)
    case systemUpdate(version: String)
    case directDownload(descriptor: AppDescriptor)

    /// Trigger an MDM policy rather than acting locally.
    /// Used when MDM owns the receipt and the agent should not touch the package.
    case mdmTrigger(policyID: String)

    public var displayName: String {
        switch self {
        case .installomator(let label, _):         return label
        case .brew(let formula, let cask):         return cask ? "\(formula) (cask)" : formula
        case .macAppStore(_, let name):            return name
        case .npmGlobal(let pkg, _):               return pkg
        case .systemUpdate(let version):           return "macOS \(version)"
        case .directDownload(let desc):            return desc.appName
        case .mdmTrigger(let policyID):            return "MDM policy \(policyID)"
        }
    }

    public var riskLevel: RiskLevel {
        switch self {
        case .systemUpdate:     return .high
        case .mdmTrigger:       return .medium
        default:                return .medium
        }
    }
}

// MARK: - Installomator Options

/// Variables passed through to Installomator at execution time.
/// Maps to Installomator's runtime variable override mechanism (KEY=value args).
public struct InstallomatorOptions: Sendable, Codable {
    public let notify: NotifyBehavior
    public let blockingProcessAction: BlockingProcessAction
    public let ignoreAppStoreApps: Bool
    public let reopen: Bool
    public let systemOwner: Bool

    public static let `default` = InstallomatorOptions(
        notify: .success,
        blockingProcessAction: .promptUser,
        ignoreAppStoreApps: false,
        reopen: true,
        systemOwner: false
    )

    public init(
        notify: NotifyBehavior,
        blockingProcessAction: BlockingProcessAction,
        ignoreAppStoreApps: Bool,
        reopen: Bool,
        systemOwner: Bool
    ) {
        self.notify = notify
        self.blockingProcessAction = blockingProcessAction
        self.ignoreAppStoreApps = ignoreAppStoreApps
        self.reopen = reopen
        self.systemOwner = systemOwner
    }

    /// Serialise to Installomator command-line argument format.
    public func asArguments() -> [String] {
        var args: [String] = []
        args.append("DEBUG=0")
        args.append("NOTIFY=\(notify.rawValue)")
        args.append("BLOCKING_PROCESS_ACTION=\(blockingProcessAction.rawValue)")
        args.append("IGNORE_APP_STORE_APPS=\(ignoreAppStoreApps ? "yes" : "no")")
        args.append("REOPEN=\(reopen ? "yes" : "no")")
        args.append("SYSTEMOWNER=\(systemOwner ? "1" : "0")")
        return args
    }

    /// Arguments for assessment mode. DEBUG=2 forces LOGGING=DEBUG regardless.
    public static func assessmentArguments() -> [String] {
        ["DEBUG=2", "NOTIFY=silent"]
    }
}

public enum NotifyBehavior: String, Sendable, Codable {
    case success = "success"
    case silent  = "silent"
    case all     = "all"
}

public enum BlockingProcessAction: String, Sendable, Codable {
    case ignore             = "ignore"
    case quit               = "quit"
    case quitKill           = "quit_kill"
    case silentFail         = "silent_fail"
    case promptUser         = "prompt_user"
    case promptUserThenKill = "prompt_user_then_kill"
    case promptUserLoop     = "prompt_user_loop"
    case tellUser           = "tell_user"
    case tellUserThenKill   = "tell_user_then_kill"
    case kill               = "kill"
}

// MARK: - App Descriptor

/// Describes a direct-download application for installs not covered by Installomator.
public struct AppDescriptor: Sendable, Codable {
    public let appName: String
    public let bundleIdentifier: String?
    public let downloadURL: URL
    public let expectedTeamID: String
    public let archiveType: ArchiveType
    public let targetDirectory: URL

    public enum ArchiveType: String, Sendable, Codable {
        case dmg, pkg, zip, tbz, pkgInDmg, pkgInZip, appInDmgInZip
    }

    public init(
        appName: String,
        bundleIdentifier: String?,
        downloadURL: URL,
        expectedTeamID: String,
        archiveType: ArchiveType,
        targetDirectory: URL = URL(fileURLWithPath: "/Applications")
    ) {
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.downloadURL = downloadURL
        self.expectedTeamID = expectedTeamID
        self.archiveType = archiveType
        self.targetDirectory = targetDirectory
    }
}

// MARK: - Deferred Update

public struct DeferredUpdate: Sendable {
    public let update: PendingUpdate
    public let reason: DeferralReason
    public let retryAfter: Date?

    public init(update: PendingUpdate, reason: DeferralReason, retryAfter: Date? = nil) {
        self.update = update
        self.reason = reason
        self.retryAfter = retryAfter
    }
}

public enum DeferralReason: Sendable, Codable {
    case userInMeeting
    case processorUnderLoad(currentUsage: Double)
    case insufficientDisk(requiredBytes: Int64, availableBytes: Int64)
    case blockingProcessActive(processName: String)
    case mdmOwned
    case userDeferred
    case policyExcluded
    case recentFailure(lastAttempt: Date, exitCode: Int)
    case outsideMaintenanceWindow
}

// MARK: - Failure Types

public enum FailureCause: Sendable, Codable {
    case insufficientDisk
    case networkFailure
    case packageReceiptConflict(packageID: String)
    case quarantineAttribute(path: URL)
    case teamIDMismatch(expected: String, found: String)
    case blockingProcessTimeout(processName: String)
    case dependencyConflict(description: String)
    case unknown(rawOutput: String)
}
