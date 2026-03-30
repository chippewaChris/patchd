import Foundation
import Core

// MARK: - Agent Events

/// Typed telemetry events emitted at each stage of the update lifecycle.
/// Never raw log strings — always structured.
public enum AgentEvent: Sendable {
    case assessmentStarted(labels: [String], timestamp: Date = .now)
    case updatePlanGenerated(plan: UpdatePlan, reasoningBackend: String, timestamp: Date = .now)
    case updateStarted(action: UpdateAction, timestamp: Date = .now)
    case updateCompleted(result: InstallResult, timestamp: Date = .now)
    case updateFailed(result: InstallResult, remediation: RemediationPlan?, timestamp: Date = .now)
    case updateDeferred(update: PendingUpdate, reason: DeferralReason, timestamp: Date = .now)
    case userNotified(message: String, action: UpdateAction?, timestamp: Date = .now)
    case escalationRequired(failure: UpdateFailure, diagnosis: RemediationPlan, timestamp: Date = .now)
    case daemonStarted(version: String, timestamp: Date = .now)
    case daemonStopped(reason: String, timestamp: Date = .now)
}

// MARK: - Reporting Engine

/// Routes AgentEvents to one or more configured sinks.
public actor ReportingEngine {

    private let sinks: [any ReportingSink]

    public init(sinks: [any ReportingSink]) {
        self.sinks = sinks
    }

    public func emit(_ event: AgentEvent) async {
        await withTaskGroup(of: Void.self) { group in
            for sink in sinks {
                group.addTask {
                    await sink.record(event)
                }
            }
        }
    }
}

// MARK: - Reporting Sink Protocol

public protocol ReportingSink: Sendable {
    func record(_ event: AgentEvent) async
}
