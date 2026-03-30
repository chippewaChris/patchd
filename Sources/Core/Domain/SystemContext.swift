import Foundation

// MARK: - System Context

/// The complete observable state of a machine at a point in time.
/// This is the input to the reasoning engine — it never receives raw strings.
public struct SystemContext: Sendable {
    public let hardwareProfile: HardwareProfile
    public let installedSoftware: [SoftwareInventory]
    public let pendingUpdates: [PendingUpdate]
    public let userContext: UserContext
    public let fleetPolicy: FleetPolicy?
    public let updateHistory: [UpdateRecord]
    public let timestamp: Date

    public init(
        hardwareProfile: HardwareProfile,
        installedSoftware: [SoftwareInventory],
        pendingUpdates: [PendingUpdate],
        userContext: UserContext,
        fleetPolicy: FleetPolicy?,
        updateHistory: [UpdateRecord],
        timestamp: Date = .now
    ) {
        self.hardwareProfile = hardwareProfile
        self.installedSoftware = installedSoftware
        self.pendingUpdates = pendingUpdates
        self.userContext = userContext
        self.fleetPolicy = fleetPolicy
        self.updateHistory = updateHistory
        self.timestamp = timestamp
    }
}

// MARK: - Hardware Profile

public struct HardwareProfile: Sendable, Codable {
    public let architecture: Architecture
    public let osVersion: OperatingSystemVersion
    public let availableDiskBytes: Int64
    public let physicalMemoryBytes: Int64
    public let isManaged: Bool              // MDM enrollment status
    public let modelIdentifier: String

    public init(
        architecture: Architecture,
        osVersion: OperatingSystemVersion,
        availableDiskBytes: Int64,
        physicalMemoryBytes: Int64,
        isManaged: Bool,
        modelIdentifier: String
    ) {
        self.architecture = architecture
        self.osVersion = osVersion
        self.availableDiskBytes = availableDiskBytes
        self.physicalMemoryBytes = physicalMemoryBytes
        self.isManaged = isManaged
        self.modelIdentifier = modelIdentifier
    }

    /// Whether this machine can use the Foundation Models reasoning backend.
    public var supportsFoundationModels: Bool {
        architecture == .appleSilicon &&
        osVersion >= OperatingSystemVersion(majorVersion: 15, minorVersion: 1, patchVersion: 0)
    }
}

public enum Architecture: String, Sendable, Codable {
    case appleSilicon = "arm64"
    case intel        = "x86_64"
}

// MARK: - User Context

/// Live user and system state used by the reasoning engine for scheduling decisions.
public struct UserContext: Sendable {
    public let currentUser: String?
    public let activeMeetingUntil: Date?        // from Calendar via EventKit
    public let microphoneInUse: Bool
    public let externalDisplayConnected: Bool   // presentation mode heuristic
    public let doNotDisturbActive: Bool
    public let cpuUsagePercent: Double
    public let activeBlockingProcesses: [String]
    public let lastUserActivityAt: Date
    public let isScreenLocked: Bool

    public init(
        currentUser: String?,
        activeMeetingUntil: Date?,
        microphoneInUse: Bool,
        externalDisplayConnected: Bool,
        doNotDisturbActive: Bool,
        cpuUsagePercent: Double,
        activeBlockingProcesses: [String],
        lastUserActivityAt: Date,
        isScreenLocked: Bool
    ) {
        self.currentUser = currentUser
        self.activeMeetingUntil = activeMeetingUntil
        self.microphoneInUse = microphoneInUse
        self.externalDisplayConnected = externalDisplayConnected
        self.doNotDisturbActive = doNotDisturbActive
        self.cpuUsagePercent = cpuUsagePercent
        self.activeBlockingProcesses = activeBlockingProcesses
        self.lastUserActivityAt = lastUserActivityAt
        self.isScreenLocked = isScreenLocked
    }

    /// Coarse signal: is the machine in an interruptible state?
    public var isInterruptible: Bool {
        guard activeMeetingUntil == nil else { return false }
        guard !microphoneInUse             else { return false }
        guard !externalDisplayConnected    else { return false }
        guard !doNotDisturbActive          else { return false }
        guard cpuUsagePercent < 70.0       else { return false }
        return true
    }

    /// True if the machine appears to be idle — no user activity recently,
    /// screen locked or no session.
    public var isIdle: Bool {
        let idleThreshold: TimeInterval = 300 // 5 minutes
        return isScreenLocked ||
               currentUser == nil ||
               Date().timeIntervalSince(lastUserActivityAt) > idleThreshold
    }
}

// MARK: - Fleet Policy

/// Policy delivered via MDM configuration profile or local override file.
/// Defines the authority boundary between the agent and MDM.
public struct FleetPolicy: Sendable, Codable {
    /// Bundle IDs where MDM owns the update — agent will not act directly.
    public let mdmOwnedBundleIDs: Set<String>

    /// Installomator labels the agent will not use (e.g. deprecated labels).
    public let excludedLabels: Set<String>

    /// Label overrides — when a label is in this map, use the value instead.
    /// e.g. ["googlechrome": "googlechromepkg", "firefox": "firefoxpkg"]
    public let preferredLabels: [String: String]

    /// Minimum risk level that requires explicit user approval before acting.
    public let requireApprovalForRiskLevel: RiskLevel

    /// Maximum number of updates to apply in a single agent session.
    public let maxUpdatesPerSession: Int

    /// If set, execution is only permitted within this window (24hr HH:MM).
    public let maintenanceWindowStart: String?
    public let maintenanceWindowEnd: String?

    /// Whether users can defer updates from the notification prompt.
    public let allowUserDeferral: Bool

    /// Maximum cumulative hours a user can defer before the update is forced.
    public let maxDeferralHours: Int

    public static let `default` = FleetPolicy(
        mdmOwnedBundleIDs: [],
        excludedLabels: ["googlechrome", "firefox"],
        preferredLabels: [
            "googlechrome": "googlechromepkg",
            "firefox":      "firefoxpkg"
        ],
        requireApprovalForRiskLevel: .high,
        maxUpdatesPerSession: 5,
        maintenanceWindowStart: nil,
        maintenanceWindowEnd: nil,
        allowUserDeferral: true,
        maxDeferralHours: 72
    )

    public init(
        mdmOwnedBundleIDs: Set<String>,
        excludedLabels: Set<String>,
        preferredLabels: [String: String],
        requireApprovalForRiskLevel: RiskLevel,
        maxUpdatesPerSession: Int,
        maintenanceWindowStart: String?,
        maintenanceWindowEnd: String?,
        allowUserDeferral: Bool,
        maxDeferralHours: Int
    ) {
        self.mdmOwnedBundleIDs = mdmOwnedBundleIDs
        self.excludedLabels = excludedLabels
        self.preferredLabels = preferredLabels
        self.requireApprovalForRiskLevel = requireApprovalForRiskLevel
        self.maxUpdatesPerSession = maxUpdatesPerSession
        self.maintenanceWindowStart = maintenanceWindowStart
        self.maintenanceWindowEnd = maintenanceWindowEnd
        self.allowUserDeferral = allowUserDeferral
        self.maxDeferralHours = maxDeferralHours
    }
}
