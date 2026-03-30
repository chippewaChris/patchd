import Foundation

// MARK: - Software Source

/// The surface from which a piece of software was installed.
/// Used to determine update authority and executor routing.
public enum SoftwareSource: Sendable, Codable, Equatable {
    case homebrew(formula: String, cask: Bool)
    case macAppStore(appID: Int)
    case installomator(label: String)
    case directDownload
    case npmGlobal(package: String)
    case systemComponent
    case mdmDelivered(policyID: String)

    /// Whether the agent has authority to update this software directly,
    /// or should defer to MDM.
    public var agentHasAuthority: Bool {
        switch self {
        case .mdmDelivered:     return false
        case .systemComponent:  return false
        default:                return true
        }
    }
}

// MARK: - Software Inventory

/// A unified representation of an installed application, regardless of source surface.
/// All inventory collectors produce this type.
public struct SoftwareInventory: Sendable, Codable, Identifiable {
    public var id: String { bundleIdentifier ?? installPath.path }

    public let appName: String
    public let bundleIdentifier: String?
    public let installedVersion: String
    public let installPath: URL
    public let source: SoftwareSource
    public let installomatorLabel: String?  // nil if no label match
    public let isMDMManaged: Bool
    public let hasMASReceipt: Bool
    public let lastUpdated: Date?

    public init(
        appName: String,
        bundleIdentifier: String?,
        installedVersion: String,
        installPath: URL,
        source: SoftwareSource,
        installomatorLabel: String? = nil,
        isMDMManaged: Bool = false,
        hasMASReceipt: Bool = false,
        lastUpdated: Date? = nil
    ) {
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.installedVersion = installedVersion
        self.installPath = installPath
        self.source = source
        self.installomatorLabel = installomatorLabel
        self.isMDMManaged = isMDMManaged
        self.hasMASReceipt = hasMASReceipt
        self.lastUpdated = lastUpdated
    }
}

// MARK: - Pending Update

/// A software title for which a newer version has been identified.
public struct PendingUpdate: Sendable, Codable, Identifiable {
    public var id: String { software.id }

    public let software: SoftwareInventory
    public let availableVersion: String
    public let riskLevel: RiskLevel
    public let blockingProcesses: [String]
    public let requiresReboot: Bool
    public let detectedAt: Date

    public init(
        software: SoftwareInventory,
        availableVersion: String,
        riskLevel: RiskLevel = .medium,
        blockingProcesses: [String] = [],
        requiresReboot: Bool = false,
        detectedAt: Date = .now
    ) {
        self.software = software
        self.availableVersion = availableVersion
        self.riskLevel = riskLevel
        self.blockingProcesses = blockingProcesses
        self.requiresReboot = requiresReboot
        self.detectedAt = detectedAt
    }
}

// MARK: - Risk Level

public enum RiskLevel: Int, Sendable, Codable, Comparable {
    case low      = 0   // background, non-critical, no blocking processes
    case medium   = 1   // requires quit of running app
    case high     = 2   // reboot required or business-critical app
    case critical = 3   // security update, expedited handling

    public static func < (lhs: RiskLevel, rhs: RiskLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Update Record

/// A historical record of a completed update attempt.
/// Retained for reasoning context and fleet telemetry.
public struct UpdateRecord: Sendable, Codable, Identifiable {
    public let id: UUID
    public let software: SoftwareInventory
    public let attemptedVersion: String
    public let outcome: UpdateOutcome
    public let executorUsed: String
    public let duration: TimeInterval
    public let timestamp: Date
    public let rawOutput: String?

    public init(
        id: UUID = UUID(),
        software: SoftwareInventory,
        attemptedVersion: String,
        outcome: UpdateOutcome,
        executorUsed: String,
        duration: TimeInterval,
        timestamp: Date = .now,
        rawOutput: String? = nil
    ) {
        self.id = id
        self.software = software
        self.attemptedVersion = attemptedVersion
        self.outcome = outcome
        self.executorUsed = executorUsed
        self.duration = duration
        self.timestamp = timestamp
        self.rawOutput = rawOutput
    }
}

public enum UpdateOutcome: Sendable, Codable {
    case success(installedVersion: String)
    case failure(exitCode: Int, cause: FailureCause?)
    case deferred(reason: DeferralReason)
    case skipped(reason: String)
}
