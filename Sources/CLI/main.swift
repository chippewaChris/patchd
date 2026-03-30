import Foundation
import Core

// MARK: - patchctl CLI Entry Point
//
// Admin/debug interface for patchd.
//
// Usage:
//   patchctl status          Show current agent state and pending updates
//   patchctl assess          Run assessment cycle and print results (no install)
//   patchctl policy          Show active fleet policy
//   patchctl history         Show recent update history
//   patchctl triage <label>  Re-run failure triage for a label

@main
struct PatchctlCLI {
    static func main() async {
        let args = CommandLine.arguments.dropFirst()

        guard let command = args.first else {
            printUsage()
            exit(1)
        }

        switch command {
        case "status":
            await StatusCommand().run()
        case "assess":
            await AssessCommand().run()
        case "policy":
            await PolicyCommand().run()
        case "history":
            await HistoryCommand().run()
        default:
            printUsage()
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        patchctl — patchd admin interface

        USAGE:
          patchctl <command>

        COMMANDS:
          status     Show current agent state and pending updates
          assess     Run assessment cycle, print results (no install)
          policy     Show active fleet policy
          history    Show recent update history

        Run as root for full functionality.
        """)
    }
}

// MARK: - Command Stubs

struct StatusCommand {
    func run() async {
        // TODO: Connect to running patchd daemon via XPC or read state file
        print("patchd status: not yet implemented")
    }
}

struct AssessCommand {
    func run() async {
        // TODO: Instantiate collectors, run assessment, print PendingUpdates
        print("patchd assess: not yet implemented")
    }
}

struct PolicyCommand {
    func run() async {
        let policy = FleetPolicy.default
        print("Active fleet policy (defaults):")
        print("  Excluded labels:        \(policy.excludedLabels.sorted().joined(separator: ", "))")
        print("  Preferred label map:    \(policy.preferredLabels)")
        print("  Max updates/session:    \(policy.maxUpdatesPerSession)")
        print("  Approval threshold:     \(policy.requireApprovalForRiskLevel)")
        print("  User deferral allowed:  \(policy.allowUserDeferral)")
        print("  Max deferral hours:     \(policy.maxDeferralHours)")
    }
}

struct HistoryCommand {
    func run() async {
        // TODO: Read from local update history store
        print("patchd history: not yet implemented")
    }
}
