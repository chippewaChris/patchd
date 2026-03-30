import Foundation
import Core

// MARK: - Foundation Models Engine
//
// On-device reasoning backend using Apple's Foundation Models framework.
// Requires: Apple Silicon + macOS 15.1+
//
// Framework: import FoundationModels (macOS 15.1+)
// The #if canImport guard in ReasoningEngineFactory ensures this is only
// instantiated on supported hardware.
//
// Implementation notes:
//   - Uses LanguageModelSession with structured output generation
//   - Tool calls map to domain types — the model never returns raw shell commands
//   - Context window is constrained (~3B parameter model); large inventories
//     should be chunked before passing to evaluateUpdatePlan
//   - No fine-tuning available — all context must be provided per-session
//   - Session state does not persist between daemon cycles

public struct FoundationModelsEngine: ReasoningEngine {

    public let backendIdentifier = "foundation-models"

    /// Whether the Foundation Models framework is available and functional
    /// on the current device at runtime.
    public var isAvailable: Bool {
        // TODO: Check FoundationModels.LanguageModel.isAvailable when framework is imported
        // Placeholder: returns false until implementation is complete
        return false
    }

    public init() {}

    public func evaluateUpdatePlan(context: SystemContext) async throws -> UpdatePlan {
        // TODO: Implement using FoundationModels.LanguageModelSession
        // Prompt strategy:
        //   1. Serialise SystemContext to a structured summary (not raw JSON dump)
        //   2. Request structured UpdatePlan output via typed generation
        //   3. Validate returned plan against policy before returning
        throw EngineError.notImplemented
    }

    public func triageFailure(
        context: SystemContext,
        failure: UpdateFailure
    ) async throws -> RemediationPlan {
        // TODO: Foundation Models ~3B param model has limited capacity for deep
        // failure triage. Consider routing complex failures to AnthropicAPIEngine.
        throw EngineError.notImplemented
    }

    public func assessDeferral(
        context: SystemContext,
        update: PendingUpdate
    ) async throws -> DeferralDecision {
        // TODO: Implement contextual deferral assessment
        // This is where Foundation Models earns its keep — scheduling decisions
        // are well within the capability of a 3B model with structured output.
        throw EngineError.notImplemented
    }

    public func explainDecision(_ decision: AgentDecision) async throws -> UserFacingExplanation {
        // TODO: Generate natural language notification copy
        throw EngineError.notImplemented
    }
}

// MARK: - Engine Error

enum EngineError: Error {
    case notImplemented
    case backendUnavailable(reason: String)
    case contextTooLarge(tokenCount: Int, limit: Int)
    case structuredOutputParsingFailed(raw: String)
}
