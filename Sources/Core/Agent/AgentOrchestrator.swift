import Foundation
import Core

// MARK: - Agent Orchestrator

/// Drives the observe → reason → plan → act → verify → report cycle.
/// Manages scheduling, retry logic, and escalation.
public actor AgentOrchestrator {

    private let configuration: AgentConfiguration
    private var collectorRegistry: CollectorRegistry?
    private var executorRouter: ExecutorRouter?

    public init(configuration: AgentConfiguration = .load()) {
        self.configuration = configuration
    }

    // MARK: - Main Loop

    public func run() async {
        await setup()

        while true {
            await runCycle()
            try? await Task.sleep(
                for: .seconds(configuration.assessmentIntervalSeconds)
            )
        }
    }

    // MARK: - Single Cycle

    private func runCycle() async {
        // TODO: Implement full observe → reason → plan → act → verify → report cycle
        // Phase 1: Collect inventory
        // Phase 2: Build SystemContext
        // Phase 3: Select reasoning backend
        // Phase 4: Evaluate update plan
        // Phase 5: Execute approved actions
        // Phase 6: Report results
    }

    // MARK: - Setup

    private func setup() async {
        // TODO: Initialise collectors, executors, reporting sinks
    }
}

// MARK: - Agent Configuration

public struct AgentConfiguration: Sendable, Codable {
    public let assessmentIntervalSeconds: Int
    public let installomatorPath: String
    public let logPath: String
    public let preferredReasoningBackend: ReasoningBackendPreference

    public enum ReasoningBackendPreference: String, Sendable, Codable {
        case auto
        case foundationModels
        case anthropic
        case ollama
        case ruleBased
    }

    public static let defaults = AgentConfiguration(
        assessmentIntervalSeconds: 3600,
        installomatorPath: "/usr/local/Installomator/Installomator.sh",
        logPath: "/private/var/log/patchd.log",
        preferredReasoningBackend: .auto
    )

    /// Load configuration from managed preferences, falling back to defaults.
    public static func load() -> AgentConfiguration {
        let domain = "com.webflow.patchd"
        guard let plistPath = UserDefaults(suiteName: domain)?.dictionaryRepresentation(),
              let data = try? JSONSerialization.data(withJSONObject: plistPath),
              let config = try? JSONDecoder().decode(AgentConfiguration.self, from: data) else {
            return .defaults
        }
        return config
    }

    public init(
        assessmentIntervalSeconds: Int,
        installomatorPath: String,
        logPath: String,
        preferredReasoningBackend: ReasoningBackendPreference
    ) {
        self.assessmentIntervalSeconds = assessmentIntervalSeconds
        self.installomatorPath = installomatorPath
        self.logPath = logPath
        self.preferredReasoningBackend = preferredReasoningBackend
    }
}
