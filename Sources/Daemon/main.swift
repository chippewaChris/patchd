import Foundation
import Core
import ReasoningEngines
import Reporting

// MARK: - patchd Daemon Entry Point

// Launched as a LaunchDaemon via com.webflow.patchd.plist
// Runs as root. See Config/com.webflow.patchd.plist.

@main
struct PatchdDaemon {
    static func main() async {
        let daemon = AgentOrchestrator()
        await daemon.run()
    }
}
