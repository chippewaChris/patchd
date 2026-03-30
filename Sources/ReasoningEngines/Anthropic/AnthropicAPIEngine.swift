import Foundation
import Core

// MARK: - Anthropic API Engine
//
// High-capability fallback backend via the Anthropic Messages API.
// Used when Foundation Models is unavailable (Intel, pre-15.1 macOS)
// or when failure triage requires deeper reasoning.
//
// API: POST https://api.anthropic.com/v1/messages
// Model: claude-sonnet-4-5 (or latest available at deploy time)
// Auth: API key retrieved from system Keychain via SecretsManager
//
// Data handling:
//   - System metadata (SW versions, OS, arch) is sent to Anthropic's API
//   - PII (hostname, username) is redacted when redactPIIFromAPIPayloads = true
//   - No conversation history is retained between daemon cycles

public struct AnthropicAPIEngine: ReasoningEngine {

    public let backendIdentifier = "anthropic-api"

    private let apiKey: String
    private let model = "claude-sonnet-4-5"
    private let apiURL = URL(string: "https://api.anthropic.com/v1/messages")!

    public init(apiKey: String) {
        self.apiKey = apiKey
    }

    public func evaluateUpdatePlan(context: SystemContext) async throws -> UpdatePlan {
        // TODO: Implement
        // Prompt strategy:
        //   1. Build structured system prompt defining the agent's role and constraints
        //   2. Serialise SystemContext into user message (redact PII if policy requires)
        //   3. Request JSON-structured UpdatePlan response
        //   4. Parse and validate against domain types before returning
        throw EngineError.notImplemented
    }

    public func triageFailure(
        context: SystemContext,
        failure: UpdateFailure
    ) async throws -> RemediationPlan {
        // TODO: Implement
        // This is the primary use case for the API backend —
        // deep failure triage where the 3B Foundation Model falls short.
        // Pass full rawOutput, exit code, and system state.
        throw EngineError.notImplemented
    }

    public func assessDeferral(
        context: SystemContext,
        update: PendingUpdate
    ) async throws -> DeferralDecision {
        // TODO: Implement
        throw EngineError.notImplemented
    }

    public func explainDecision(_ decision: AgentDecision) async throws -> UserFacingExplanation {
        // TODO: Implement
        throw EngineError.notImplemented
    }

    // MARK: - Private

    private func redact(_ context: SystemContext) -> SystemContext {
        // TODO: Strip hostname, username from context before serialising for API call
        // Controlled by FleetPolicy.redactPIIFromAPIPayloads
        return context
    }
}
