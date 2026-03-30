import Foundation
import Core

// MARK: - Local Log Sink
//
// Writes structured JSON events to /private/var/log/patchd.log
// One JSON object per line — compatible with log aggregators and `jq`.

public actor LocalLogSink: ReportingSink {

    private let logPath: String
    private let encoder: JSONEncoder

    public init(logPath: String = "/private/var/log/patchd.log") {
        self.logPath = logPath
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.encoder.outputFormatting = .sortedKeys
    }

    public func record(_ event: AgentEvent) async {
        guard let line = serialize(event) else { return }
        appendLine(line)
    }

    // MARK: - Serialisation

    private func serialize(_ event: AgentEvent) -> String? {
        var dict: [String: Any] = [
            "timestamp": ISO8601DateFormatter().string(from: .now),
            "host": Host.current().localizedName ?? "unknown"
        ]

        switch event {
        case .assessmentStarted(let labels, let ts):
            dict["event"] = "assessment_started"
            dict["labels"] = labels
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .updatePlanGenerated(let plan, let backend, let ts):
            dict["event"] = "update_plan_generated"
            dict["action_count"] = plan.actions.count
            dict["deferred_count"] = plan.deferredUpdates.count
            dict["risk"] = "\(plan.riskAssessment)"
            dict["requires_reboot"] = plan.requiresReboot
            dict["reasoning_backend"] = backend
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .updateStarted(let action, let ts):
            dict["event"] = "update_started"
            dict["action"] = action.displayName
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .updateCompleted(let result, let ts):
            dict["event"] = "update_completed"
            dict["action"] = result.action.displayName
            dict["exit_code"] = result.exitCode
            dict["duration_seconds"] = result.duration
            dict["installed_version"] = result.installedVersion ?? "unknown"
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .updateFailed(let result, _, let ts):
            dict["event"] = "update_failed"
            dict["action"] = result.action.displayName
            dict["exit_code"] = result.exitCode
            dict["duration_seconds"] = result.duration
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .updateDeferred(let update, let reason, let ts):
            dict["event"] = "update_deferred"
            dict["app"] = update.software.appName
            dict["reason"] = "\(reason)"
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .escalationRequired(let failure, _, let ts):
            dict["event"] = "escalation_required"
            dict["action"] = failure.action.displayName
            dict["exit_code"] = failure.exitCode
            dict["attempt"] = failure.attemptNumber
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .daemonStarted(let version, let ts):
            dict["event"] = "daemon_started"
            dict["version"] = version
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        case .daemonStopped(let reason, let ts):
            dict["event"] = "daemon_stopped"
            dict["reason"] = reason
            dict["timestamp"] = ISO8601DateFormatter().string(from: ts)

        default:
            dict["event"] = "unknown"
        }

        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let line = String(data: data, encoding: .utf8) else { return nil }
        return line
    }

    // MARK: - File Write

    private func appendLine(_ line: String) {
        let lineWithNewline = line + "\n"
        guard let data = lineWithNewline.data(using: .utf8) else { return }

        if FileManager.default.fileExists(atPath: logPath) {
            if let handle = FileHandle(forWritingAtPath: logPath) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            }
        } else {
            try? data.write(to: URL(fileURLWithPath: logPath), options: .atomic)
        }
    }
}
