import Foundation
import Core

// MARK: - Rule-Based Engine

/// Deterministic fallback reasoning engine. No AI backend required.
///
/// Applies hard-coded heuristics for scheduling and escalates all failures
/// to IT without automated triage. Ensures the agent degrades gracefully
/// when Foundation Models, Ollama, and the Anthropic API are all unavailable.
public struct RuleBasedEngine: ReasoningEngine {

    public let backendIdentifier = "rule-based"

    public init() {}

    // MARK: - Evaluate Update Plan

    public func evaluateUpdatePlan(context: SystemContext) async throws -> UpdatePlan {
        let policy = context.fleetPolicy ?? .default

        var actions: [UpdateAction] = []
        var deferred: [DeferredUpdate] = []

        // Apply maintenance window check first
        if let window = maintenanceWindow(from: policy), !window.isActive {
            return UpdatePlan(
                actions: [],
                deferredUpdates: context.pendingUpdates.map {
                    DeferredUpdate(update: $0, reason: .outsideMaintenanceWindow)
                },
                estimatedDurationSeconds: 0,
                requiresReboot: false,
                riskAssessment: .low,
                userMessage: nil
            )
        }

        let cap = min(context.pendingUpdates.count, policy.maxUpdatesPerSession)

        for update in context.pendingUpdates.prefix(cap) {
            let decision = try await assessDeferral(context: context, update: update)
            if decision.shouldDefer, let reason = decision.reason {
                deferred.append(DeferredUpdate(
                    update: update,
                    reason: reason,
                    retryAfter: decision.retryAfter
                ))
            } else {
                actions.append(contentsOf: actionsFor(update: update, policy: policy))
            }
        }

        // Anything beyond the session cap is deferred
        for update in context.pendingUpdates.dropFirst(cap) {
            deferred.append(DeferredUpdate(update: update, reason: .policyExcluded))
        }

        let requiresReboot = actions.contains {
            if case .systemUpdate = $0 { return true }
            return false
        }

        return UpdatePlan(
            actions: actions,
            deferredUpdates: deferred,
            estimatedDurationSeconds: actions.count * 120,
            requiresReboot: requiresReboot,
            riskAssessment: actions.map { $0.riskLevel }.max() ?? .low
        )
    }

    // MARK: - Triage Failure

    public func triageFailure(
        context: SystemContext,
        failure: UpdateFailure
    ) async throws -> RemediationPlan {
        // Rule-based triage: pattern-match known exit codes and output fragments
        let cause = inferCause(from: failure)
        let canRemediate: Bool
        let actions: [RemediationAction]

        switch cause {
        case .insufficientDisk:
            canRemediate = false
            actions = [.escalateToIT(message: "Insufficient disk space for update of \(failure.action.displayName)")]
        case .networkFailure:
            canRemediate = true
            actions = [.retryAfterDelay(seconds: 300)]
        case .blockingProcessTimeout(let name):
            canRemediate = false
            actions = [.escalateToIT(message: "Blocking process '\(name)' could not be quit for update of \(failure.action.displayName)")]
        default:
            canRemediate = false
            actions = [.escalateToIT(message: "Update of \(failure.action.displayName) failed with exit code \(failure.exitCode). Manual investigation required.")]
        }

        return RemediationPlan(
            likelyCause: cause,
            canSelfRemediate: canRemediate,
            remediationActions: actions,
            escalationMessage: actions.compactMap {
                if case .escalateToIT(let msg) = $0 { return msg }
                return nil
            }.first
        )
    }

    // MARK: - Assess Deferral

    public func assessDeferral(
        context: SystemContext,
        update: PendingUpdate
    ) async throws -> DeferralDecision {
        let user = context.userContext
        let policy = context.fleetPolicy ?? .default

        // Meeting in progress
        if let meetingEnd = user.activeMeetingUntil, meetingEnd > Date() {
            return .defer_(reason: .userInMeeting, retryAfter: meetingEnd)
        }

        // Microphone in use (could be a call, recording, etc.)
        if user.microphoneInUse {
            return .defer_(
                reason: .userInMeeting,
                retryAfter: Date().addingTimeInterval(900)
            )
        }

        // CPU under heavy load
        if user.cpuUsagePercent > 80 {
            return .defer_(
                reason: .processorUnderLoad(currentUsage: user.cpuUsagePercent),
                retryAfter: Date().addingTimeInterval(300)
            )
        }

        // External display connected — likely presenting
        if user.externalDisplayConnected && !user.isIdle {
            return .defer_(
                reason: .userInMeeting,
                retryAfter: Date().addingTimeInterval(1800)
            )
        }

        // DND active
        if user.doNotDisturbActive {
            return .defer_(
                reason: .userInMeeting,
                retryAfter: Date().addingTimeInterval(3600)
            )
        }

        // High risk requires approval — rule-based engine escalates rather than prompts
        if update.riskLevel >= policy.requireApprovalForRiskLevel {
            return .defer_(
                reason: .policyExcluded,
                userMessage: "Update of \(update.software.appName) requires IT approval."
            )
        }

        return .proceed()
    }

    // MARK: - Explain Decision

    public func explainDecision(_ decision: AgentDecision) async throws -> UserFacingExplanation {
        switch decision {
        case .willUpdate(let actions, _):
            let names = actions.prefix(3).map { $0.displayName }.joined(separator: ", ")
            let more = actions.count > 3 ? " and \(actions.count - 3) more" : ""
            return UserFacingExplanation(
                title: "Software updates available",
                body: "patchd will update \(names)\(more).",
                primaryActionLabel: "Update Now",
                secondaryActionLabel: "Later"
            )
        case .willDefer(let updates, _):
            return UserFacingExplanation(
                title: "Updates deferred",
                body: "\(updates.count) update(s) will be applied when the machine is idle.",
                primaryActionLabel: nil,
                secondaryActionLabel: nil
            )
        case .requiresApproval(let actions):
            return UserFacingExplanation(
                title: "Update requires approval",
                body: "\(actions.first?.displayName ?? "An update") requires IT approval before installing.",
                primaryActionLabel: nil,
                secondaryActionLabel: nil
            )
        case .escalating(let failure, _):
            return UserFacingExplanation(
                title: "Update failed",
                body: "Failed to update \(failure.action.displayName). IT has been notified.",
                primaryActionLabel: nil,
                secondaryActionLabel: nil
            )
        }
    }

    // MARK: - Private Helpers

    private func actionsFor(update: PendingUpdate, policy: FleetPolicy) -> [UpdateAction] {
        let software = update.software

        // MDM-managed — trigger policy, don't act directly
        if software.isMDMManaged {
            return [.mdmTrigger(policyID: "")]
        }

        // Resolve preferred label from policy
        if var label = software.installomatorLabel {
            label = policy.preferredLabels[label] ?? label
            if policy.excludedLabels.contains(label) { return [] }
            return [.installomator(label: label, options: .default)]
        }

        // Homebrew
        if case .homebrew(let formula, let cask) = software.source {
            return [.brew(formula: formula, cask: cask)]
        }

        // Mac App Store
        if case .macAppStore(let appID) = software.source {
            return [.macAppStore(appID: appID, appName: software.appName)]
        }

        return []
    }

    private func inferCause(from failure: UpdateFailure) -> FailureCause {
        let output = failure.rawOutput.lowercased()

        if output.contains("no space left") || output.contains("disk full") {
            return .insufficientDisk
        }
        if output.contains("curl") && output.contains("error") {
            return .networkFailure
        }
        if output.contains("team id") && output.contains("do not match") {
            return .teamIDMismatch(expected: "", found: "")
        }
        if output.contains("could not quit") || output.contains("blocking process") {
            // Best effort — extract process name if possible
            return .blockingProcessTimeout(processName: "unknown")
        }
        return .unknown(rawOutput: failure.rawOutput)
    }

    private struct MaintenanceWindow {
        let start: Date
        let end: Date
        var isActive: Bool { (start...end).contains(Date()) }
    }

    private func maintenanceWindow(from policy: FleetPolicy) -> MaintenanceWindow? {
        guard let startStr = policy.maintenanceWindowStart,
              let endStr = policy.maintenanceWindowEnd else { return nil }

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let calendar = Calendar.current
        let now = Date()

        guard let startTime = formatter.date(from: startStr),
              let endTime = formatter.date(from: endStr) else { return nil }

        let startComponents = calendar.dateComponents([.hour, .minute], from: startTime)
        let endComponents = calendar.dateComponents([.hour, .minute], from: endTime)

        guard let windowStart = calendar.nextDate(
                after: now,
                matching: startComponents,
                matchingPolicy: .nextTime,
                direction: .backward),
              let windowEnd = calendar.nextDate(
                after: windowStart,
                matching: endComponents,
                matchingPolicy: .nextTime) else { return nil }

        return MaintenanceWindow(start: windowStart, end: windowEnd)
    }
}
