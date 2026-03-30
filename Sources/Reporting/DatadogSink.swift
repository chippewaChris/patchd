import Foundation
import Core

// MARK: - Datadog Sink
//
// Forwards AgentEvents to Datadog's HTTP log intake endpoint.
// Uses the same endpoint format as Installomator's native Datadog integration
// for continuity with existing fleet logging infrastructure.
//
// Requires: datadogAPIKey set in fleet policy or agent configuration.
// Endpoint: https://http-intake.logs.datadoghq.com/v1/input

public actor DatadogSink: ReportingSink {

    private let apiKey: String
    private let intakeURL = URL(string: "https://http-intake.logs.datadoghq.com/v1/input")!
    private let session: URLSession

    public init(apiKey: String) {
        self.apiKey = apiKey
        self.session = URLSession(configuration: .ephemeral)
    }

    public func record(_ event: AgentEvent) async {
        // TODO: Implement Datadog HTTP log intake submission
        // Format should be compatible with Installomator's existing Datadog format
        // for unified fleet log visibility across both tools.
    }
}
