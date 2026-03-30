import Testing
import Foundation
@testable import Core

// MARK: - InstallomatorOutputParser Tests
//
// Fixtures derived from real Installomator DEBUG=2 output observed in the wild.
// See Installomator issue #1651 for reference output (googlechromeenterprise DEBUG=2).

struct InstallomatorOutputParserTests {

    let parser = InstallomatorOutputParser()

    // MARK: - Assessment Parsing

    @Test("Parses installed and available version from DEBUG=2 output")
    func parsesVersionDelta() throws {
        let output = """
        2024-05-10 12:29:54 : REQ   : googlechromeenterprise : ################## Start Installomator v. 10.5
        2024-05-10 12:29:55 : DEBUG : googlechromeenterprise : appNewVersion=124.0.6367.201
        2024-05-10 12:30:03 : INFO  : googlechromeenterprise : App(s) found: /Applications/Google Chrome.app
        2024-05-10 12:30:03 : INFO  : googlechromeenterprise : found app at /Applications/Google Chrome.app, version 124.0.6367.156, on versionKey CFBundleShortVersionString
        2024-05-10 12:30:03 : DEBUG : googlechromeenterprise : Deleting /var/folders/...
        2024-05-10 12:30:03 : REQ   : googlechromeenterprise : ################## End Installomator, exit code 0
        """

        let result = try parser.parseAssessment(output: output, exitCode: 0, label: "googlechromeenterprise")

        #expect(result.installedVersion == "124.0.6367.156")
        #expect(result.availableVersion == "124.0.6367.201")
        #expect(result.exitCode == 0)
        #expect(result.updateAvailable == true)
        #expect(result.blockingProcesses.isEmpty)
    }

    @Test("Detects app not installed")
    func detectsNotInstalled() throws {
        let output = """
        2024-05-10 12:29:54 : REQ   : zoom : ################## Start Installomator v. 10.9beta
        2024-05-10 12:29:55 : DEBUG : zoom : appNewVersion=6.2.0
        2024-05-10 12:29:55 : WARN  : zoom : could not find Zoom.app
        2024-05-10 12:29:55 : WARN  : zoom : No previous app found
        2024-05-10 12:29:55 : REQ   : zoom : ################## End Installomator, exit code 0
        """

        let result = try parser.parseAssessment(output: output, exitCode: 0, label: "zoom")

        #expect(result.installedVersion == nil)
        #expect(result.availableVersion == "6.2.0")
        #expect(result.notInstalled == true)
        #expect(result.updateAvailable == false)
    }

    @Test("Parses blocking processes")
    func parsesBlockingProcesses() throws {
        let output = """
        2024-05-10 12:29:54 : REQ   : zoom : ################## Start Installomator v. 10.9beta
        2024-05-10 12:29:55 : DEBUG : zoom : appNewVersion=6.2.0
        2024-05-10 12:29:55 : INFO  : zoom : found app at /Applications/zoom.us.app, version 6.1.0, on versionKey CFBundleShortVersionString
        2024-05-10 12:29:56 : INFO  : zoom : found blocking process zoom.us
        2024-05-10 12:29:56 : REQ   : zoom : ################## End Installomator, exit code 0
        """

        let result = try parser.parseAssessment(output: output, exitCode: 0, label: "zoom")

        #expect(result.blockingProcesses == ["zoom.us"])
        #expect(result.updateAvailable == true)
    }

    @Test("Correctly parses exit code from REQ line, not process exit code")
    func parsesExitCodeFromREQLine() throws {
        // Installomator may exit 0 at process level but log a different code.
        // We trust the REQ line exit code.
        let output = """
        2024-05-10 12:29:54 : REQ   : slack : ################## Start Installomator v. 10.9beta
        2024-05-10 12:29:55 : ERROR : slack : App previously installed from App Store, and we respect that
        2024-05-10 12:29:55 : REQ   : slack : ################## End Installomator, exit code 23
        """

        let result = try parser.parseAssessment(output: output, exitCode: 0, label: "slack")

        // Exit code 23 = MAS receipt found, IGNORE_APP_STORE_APPS=no
        #expect(result.exitCode == 23)
    }

    // MARK: - Post-Install Version Extraction (DEBUG=0)

    @Test("Extracts installed version from DEBUG=0 output")
    func extractsPostInstallVersion() {
        let output = """
        2024-05-10 12:30:03 : REQ   : googlechromeenterprise : Installed Google Chrome, version 124.0.6367.201
        2024-05-10 12:30:03 : REQ   : googlechromeenterprise : ################## End Installomator, exit code 0
        """

        let version = parser.extractInstalledVersion(from: output)
        #expect(version == "124.0.6367.201")
    }

    @Test("Returns nil when no post-install version line present")
    func returnsNilForMissingPostInstallVersion() {
        let output = """
        2024-05-10 12:30:03 : INFO  : zoom : Installed Zoom
        2024-05-10 12:30:03 : REQ   : zoom : ################## End Installomator, exit code 0
        """
        // "Installed Zoom" without a version number should return nil
        let version = parser.extractInstalledVersion(from: output)
        #expect(version == nil)
    }

    // MARK: - LOGGING Override Behavior

    @Test("DEBUG=2 forces LOGGING=DEBUG — parser handles full debug output without crashing")
    func handlesFullDebugOutput() throws {
        // When DEBUG != 0, Installomator sets LOGGING=DEBUG unconditionally.
        // The parser must handle the full verbose output gracefully.
        let output = """
        2024-05-10 12:29:54 : REQ   : 1password8 : ################## Start Installomator v. 10.9beta
        2024-05-10 12:29:54 : INFO  : 1password8 : ################## Version: 10.9beta
        2024-05-10 12:29:54 : DEBUG : 1password8 : DEBUG mode 2 enabled.
        2024-05-10 12:29:54 : DEBUG : 1password8 : name=1Password
        2024-05-10 12:29:54 : DEBUG : 1password8 : type=pkg
        2024-05-10 12:29:54 : DEBUG : 1password8 : downloadURL=https://downloads.1password.com/mac/1Password.pkg
        2024-05-10 12:29:54 : DEBUG : 1password8 : appNewVersion=8.10.40
        2024-05-10 12:29:55 : INFO  : 1password8 : found app at /Applications/1Password 7.app, version 7.9.11, on versionKey CFBundleShortVersionString
        2024-05-10 12:29:55 : INFO  : 1password8 : found blocking process 1Password 7
        2024-05-10 12:29:55 : INFO  : 1password8 : found blocking process 1Password Extension Helper
        2024-05-10 12:29:55 : DEBUG : 1password8 : DEBUG mode 2 enabled, not installing anything, exiting
        2024-05-10 12:29:55 : REQ   : 1password8 : ################## End Installomator, exit code 0
        """

        let result = try parser.parseAssessment(output: output, exitCode: 0, label: "1password8")

        #expect(result.installedVersion == "7.9.11")
        #expect(result.availableVersion == "8.10.40")
        #expect(result.blockingProcesses.count == 2)
        #expect(result.blockingProcesses.contains("1Password 7"))
        #expect(result.blockingProcesses.contains("1Password Extension Helper"))
        #expect(result.updateAvailable == true)
    }
}
