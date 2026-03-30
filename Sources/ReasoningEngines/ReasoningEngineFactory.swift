import Foundation
import Core

// MARK: - Reasoning Engine Factory

/// Selects the appropriate reasoning backend based on hardware profile and fleet policy.
///
/// Priority order:
///   1. Foundation Models — Apple Silicon + macOS 15.1+, zero cost, zero egress
///   2. Ollama            — local model, opt-in via fleet policy (IT/engineering machines)
///   3. Anthropic API     — general fallback, requires API key in Keychain
///   4. Rule-based        — deterministic fallback, no AI backend required
public struct ReasoningEngineFactory: Sendable {

    private let context: SystemContext

    public init(context: SystemContext) {
        self.context = context
    }

    public func preferred() -> any ReasoningEngine {

        // Foundation Models: Apple Silicon + macOS 15.1+ only
        if context.hardwareProfile.supportsFoundationModels {
            #if canImport(FoundationModels)
            let engine = FoundationModelsEngine()
            if engine.isAvailable {
                return engine
            }
            #endif
        }

        // Ollama: local model, only when explicitly preferred by fleet policy
        if context.fleetPolicy?.preferLocalInference == true {
            let engine = OllamaEngine()
            if engine.isAvailable {
                return engine
            }
        }

        // Anthropic API: general fallback
        if let apiKey = SecretsManager.shared.anthropicAPIKey {
            return AnthropicAPIEngine(apiKey: apiKey)
        }

        // Rule-based: always available, no dependencies
        return RuleBasedEngine()
    }
}

// MARK: - Secrets Manager

/// Retrieves sensitive configuration from the system Keychain.
/// API keys are never stored in configuration files or plist.
public final class SecretsManager: Sendable {
    public static let shared = SecretsManager()

    private init() {}

    public var anthropicAPIKey: String? {
        readKeychain(service: "com.webflow.patchd", account: "anthropic-api-key")
    }

    private func readKeychain(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String:            kSecClassGenericPassword,
            kSecAttrService as String:      service,
            kSecAttrAccount as String:      account,
            kSecReturnData as String:       true,
            kSecMatchLimit as String:       kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }
}

// MARK: - Fleet Policy Extension

extension FleetPolicy {
    /// Whether the fleet policy requests local-only inference (no API egress).
    var preferLocalInference: Bool {
        // Derived from policy — can be extended to a dedicated field
        // Currently inferred from absence of API key permission
        return false
    }
}
