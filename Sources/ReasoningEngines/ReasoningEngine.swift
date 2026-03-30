import Foundation
import Core

// MARK: - Reasoning Engine Protocol

/// The AI reasoning interface. Speaks entirely in domain types — never strings or prompts.
/// Each backend (Foundation Models, Anthropic API, Ollama, rule-based) implements this protocol.
/// The orchestrator never touches prompts, completions, or token counts.
public protocol ReasoningEngine: Sendable {

    /// Evaluate the full system state and return an ordered, typed update plan.
    func evaluateUpdatePlan(context: SystemContext) async throws -> UpdatePlan

    /// Given a specific failure, determine the most likely cause and a remediation plan.
    func triageFailure(context: SystemContext, failure: UpdateFailure) async throws -> RemediationPlan

    /// Given a pending update and current context, decide whether to defer and why.
    func assessDeferral(context: SystemContext, update: PendingUpdate) async throws -> DeferralDecision

    /// Produce a user-facing natural language explanation of an agent decision.
    /// Used for notification copy — should be concise and non-technical.
    func explainDecision(_ decision: AgentDecision) async throws -> UserFacingExplanation

    /// Display name for this backend, used in telemetry.
    var backendIdentifier: String { get }
}

// MARK: - Update Failure

/// The full context of a failed update attempt, passed to triageFailure.
public struct UpdateFailure: Sendable {
    public let action: UpdateAction
    public let exitCode: Int
    public let rawOutput: String
    public let systemStateAtFailure: SystemContext
    public let attemptNumber: Int
    public let occurredAt: Date

    public init(
        action: UpdateAction,
        exitCode: Int,
        rawOutput: String,
        systemStateAtFailure: SystemContext,
        attemptNumber: Int,
        occurredAt: Date = .now
    ) {
        self.action = action
        self.exitCode = exitCode
        self.rawOutput = rawOutput
        self.systemStateAtFailure = systemStateAtFailure
        self.attemptNumber = attemptNumber
        self.occurredAt = occurredAt
    }
}

// MARK: - Remediation Plan

public struct RemediationPlan: Sendable {
    public let likelyCause: FailureCause
    public let canSelfRemediate: Bool
    public let remediationActions: [RemediationAction]

    /// Human-readable message surfaced to IT when escalating.
    /// Should include the diagnosed cause and what was attempted.
    public let escalationMessage: String?

    public init(
        likelyCause: FailureCause,
        canSelfRemediate: Bool,
        remediationActions: [RemediationAction],
        escalationMessage: String? = nil
    ) {
        self.likelyCause = likelyCause
        self.canSelfRemediate = canSelfRemediate
        self.remediationActions = remediationActions
        self.escalationMessage = escalationMessage
    }
}

public enum RemediationAction: Sendable {
    case clearQuarantine(path: URL)
    case freeSpaceRequired(bytes: Int64)
    case retryAfterDelay(seconds: TimeInterval)
    case forceQuitBlockingProcess(name: String)
    case resetPackageReceipt(packageID: String)
    case escalateToIT(message: String)
    case tryAlternativeLabel(label: String)
}

// MARK: - Deferral Decision

public struct DeferralDecision: Sendable {
    public let shouldDefer: Bool
    public let reason: DeferralReason?
    public let retryAfter: Date?
    public let userMessage: String?

    public static func proceed() -> DeferralDecision {
        DeferralDecision(shouldDefer: false, reason: nil, retryAfter: nil, userMessage: nil)
    }

    public static func defer_(
        reason: DeferralReason,
        retryAfter: Date? = nil,
        userMessage: String? = nil
    ) -> DeferralDecision {
        DeferralDecision(
            shouldDefer: true,
            reason: reason,
            retryAfter: retryAfter,
            userMessage: userMessage
        )
    }

    public init(
        shouldDefer: Bool,
        reason: DeferralReason?,
        retryAfter: Date?,
        userMessage: String?
    ) {
        self.shouldDefer = shouldDefer
        self.reason = reason
        self.retryAfter = retryAfter
        self.userMessage = userMessage
    }
}

// MARK: - Agent Decision

/// A decision the agent has made, passed to explainDecision for user-facing copy.
public enum AgentDecision: Sendable {
    case willUpdate(actions: [UpdateAction], estimatedDuration: TimeInterval)
    case willDefer(updates: [PendingUpdate], reasons: [DeferralReason])
    case requiresApproval(actions: [UpdateAction])
    case escalating(failure: UpdateFailure, diagnosis: RemediationPlan)
}

// MARK: - User Facing Explanation

public struct UserFacingExplanation: Sendable {
    /// Short title for notification banner. ≤50 chars.
    public let title: String

    /// Body copy for notification or dialog. ≤200 chars.
    public let body: String

    /// Optional action label for the primary button (e.g. "Update Now").
    public let primaryActionLabel: String?

    /// Optional action label for the secondary button (e.g. "Later").
    public let secondaryActionLabel: String?

    public init(
        title: String,
        body: String,
        primaryActionLabel: String? = nil,
        secondaryActionLabel: String? = nil
    ) {
        self.title = title
        self.body = body
        self.primaryActionLabel = primaryActionLabel
        self.secondaryActionLabel = secondaryActionLabel
    }
}
