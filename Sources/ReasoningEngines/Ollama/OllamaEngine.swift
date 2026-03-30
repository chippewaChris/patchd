import Foundation
import Core

// MARK: - Ollama Engine
//
// Local model backend via the Ollama HTTP API.
// Intended for IT/engineering workstations and environments where
// API egress is prohibited but Foundation Models is unavailable (Intel Macs).
//
// Requires: Ollama installed and running (http://localhost:11434)
// Recommended models: llama3.1, mistral-nemo — balance of capability vs RAM
//
// Not recommended for general fleet deployment due to:
//   - Variable performance depending on model size and available RAM
//   - Requires Ollama as a managed dependency on the endpoint
//   - No guaranteed model availability across fleet

public struct OllamaEngine: ReasoningEngine {

    public let backendIdentifier = "ollama"

    private let baseURL: URL
    private let model: String

    /// Whether Ollama is running and reachable on this machine.
    public var isAvailable: Bool {
        // TODO: Check if Ollama process is running and API is responsive
        // Quick check: attempt HEAD on http://localhost:11434/api/tags
        return false
    }

    public init(
        baseURL: URL = URL(string: "http://localhost:11434")!,
        model: String = "llama3.1"
    ) {
        self.baseURL = baseURL
        self.model = model
    }

    public func evaluateUpdatePlan(context: SystemContext) async throws -> UpdatePlan {
        // TODO: Implement via Ollama /api/generate or /api/chat
        // Use structured JSON output mode (Ollama format parameter)
        throw EngineError.notImplemented
    }

    public func triageFailure(
        context: SystemContext,
        failure: UpdateFailure
    ) async throws -> RemediationPlan {
        throw EngineError.notImplemented
    }

    public func assessDeferral(
        context: SystemContext,
        update: PendingUpdate
    ) async throws -> DeferralDecision {
        throw EngineError.notImplemented
    }

    public func explainDecision(_ decision: AgentDecision) async throws -> UserFacingExplanation {
        throw EngineError.notImplemented
    }
}
