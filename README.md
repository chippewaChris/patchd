# patchd

An AI-native macOS daemon that manages software currency across client endpoints. It unifies inventory collection across all software surfaces, applies contextual reasoning to schedule and execute updates safely, and integrates with existing MDM infrastructure rather than replacing it.

---

## Table of Contents

- [Overview](#overview)
- [Goals](#goals)
- [Non-Goals](#non-goals)
- [Architecture](#architecture)
  - [System Diagram](#system-diagram)
  - [Component Overview](#component-overview)
  - [Domain Model](#domain-model)
  - [Reasoning Engine Abstraction](#reasoning-engine-abstraction)
  - [Installomator Integration](#installomator-integration)
  - [Inventory Collection](#inventory-collection)
  - [Context Awareness](#context-awareness)
  - [Action Execution](#action-execution)
  - [Reporting and Telemetry](#reporting-and-telemetry)
- [Installomator Integration Deep Dive](#installomator-integration-deep-dive)
  - [DEBUG Mode Behavior](#debug-mode-behavior)
  - [Output Parsing Strategy](#output-parsing-strategy)
  - [Label Resolution](#label-resolution)
- [Reasoning Backends](#reasoning-backends)
  - [Apple Foundation Models](#apple-foundation-models)
  - [Anthropic API](#anthropic-api)
  - [Ollama](#ollama)
  - [Backend Selection Logic](#backend-selection-logic)
- [MDM Relationship](#mdm-relationship)
- [Security Model](#security-model)
- [Repository Structure](#repository-structure)
- [Configuration](#configuration)
- [Requirements](#requirements)

---

## Overview

Traditional endpoint software management is a decision tree: check version, compare, install if different. This works until it doesn't — update failures are silent, scheduling is blunt, and failure triage requires a human. This project replaces the decision tree with an agent that reasons about its environment.

The agent runs as a LaunchDaemon, maintains a continuous picture of software state across all surfaces (Homebrew, Mac App Store, direct-download applications, npm globals, system updates), applies contextual judgment about when and how to act, and produces structured telemetry suitable for fleet-wide visibility.

The AI layer earns its place in four specific ways:

1. **Contextual scheduling** — The agent reads system signals (active meetings, microphone state, CPU load, display configuration, Do Not Disturb status) before deciding whether to act, defer, or prompt the user.

2. **Failure triage** — When an update fails, the agent reasons about why: disk space, network conditions, package receipt conflicts, quarantine attributes, transitive dependency issues. It either self-heals or escalates with a pre-diagnosed report.

3. **Risk-aware rollout** — Not all machines should receive updates at the same time. The agent understands device role, criticality, and recent update history to avoid contributing to fleet-wide blast radius.

4. **Natural language interface** — Users receive conversational notifications rather than cryptic MDM dialogs. IT receives structured, queryable telemetry rather than log files.

---

## Goals

- Maintain software currency across heterogeneous software surfaces on macOS endpoints
- Reason about user context before taking disruptive action
- Integrate with, not replace, existing MDM infrastructure
- Provide fleet-wide visibility into software state and update history
- Produce actionable failure diagnostics rather than raw log output
- Support swappable AI reasoning backends to accommodate fleet diversity and policy constraints
- Operate with zero recurring per-device inference cost where Apple Silicon and macOS 15.1+ are available

---

## Non-Goals

- This is not an MDM replacement. Policy authority remains with the MDM. The agent defers to MDM-managed receipts and does not overwrite packages that MDM owns.
- This is not a security scanning tool. Version currency is not the same as vulnerability management.
- This is not a general-purpose automation framework. Scope is limited to software update lifecycle.
- This does not manage iOS, iPadOS, or tvOS devices.

---

## Architecture

### System Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                         Agent Daemon                                 │
│                   (LaunchDaemon, runs as root)                       │
│                                                                       │
│  ┌─────────────────────────────────────────────────────────────┐    │
│  │                     Orchestration Loop                       │    │
│  │          Observe → Reason → Plan → Act → Verify → Report    │    │
│  └──────────────────────────┬──────────────────────────────────┘    │
│                              │                                        │
│         ┌────────────────────┼────────────────────┐                  │
│         ▼                    ▼                    ▼                  │
│  ┌──────────────┐   ┌────────────────┐   ┌───────────────────┐      │
│  │  Inventory   │   │    Context     │   │    Fleet Policy    │      │
│  │  Collector   │   │    Monitor     │   │    (MDM/local)     │      │
│  └──────┬───────┘   └───────┬────────┘   └────────┬──────────┘      │
│         │                   │                      │                  │
│         └───────────────────┼──────────────────────┘                 │
│                             │                                         │
│                             ▼                                         │
│                  ┌──────────────────────┐                            │
│                  │   SystemContext      │                            │
│                  │   (unified state)    │                            │
│                  └──────────┬───────────┘                            │
│                             │                                         │
│                             ▼                                         │
│                  ┌──────────────────────┐                            │
│                  │   Reasoning Engine   │◄── Protocol (swappable)    │
│                  │                      │                            │
│                  │  FoundationModels /  │                            │
│                  │  Anthropic API /     │                            │
│                  │  Ollama              │                            │
│                  └──────────┬───────────┘                            │
│                             │                                         │
│                             ▼                                         │
│                  ┌──────────────────────┐                            │
│                  │     Update Plan      │                            │
│                  │  (typed, ordered,    │                            │
│                  │   with deferrals)    │                            │
│                  └──────────┬───────────┘                            │
│                             │                                         │
│         ┌───────────────────┼───────────────────┐                   │
│         ▼                   ▼                   ▼                   │
│  ┌─────────────┐   ┌─────────────────┐   ┌───────────────┐         │
│  │Installomator│   │ DirectDownload  │   │  MDMExecutor  │         │
│  │  Executor   │   │    Executor     │   │  (trigger MDM │         │
│  │             │   │                 │   │   policy)     │         │
│  └─────────────┘   └─────────────────┘   └───────────────┘         │
│         │                   │                   │                    │
│         └───────────────────┼───────────────────┘                   │
│                             │                                         │
│                             ▼                                         │
│                  ┌──────────────────────┐                            │
│                  │  Reporting Layer     │                            │
│                  │  (telemetry, fleet   │                            │
│                  │   visibility)        │                            │
│                  └──────────────────────┘                            │
└─────────────────────────────────────────────────────────────────────┘
```

### Component Overview

| Component | Responsibility |
|---|---|
| **Orchestration Loop** | Drives the observe-reason-plan-act-verify-report cycle. Manages scheduling, retry logic, and escalation. |
| **Inventory Collector** | Gathers installed software state across all surfaces. Produces a unified `[SoftwareInventory]` regardless of source. |
| **Context Monitor** | Continuously observes user and system state. Signals the orchestrator when conditions change (meeting starts, machine goes idle, disk fills up). |
| **Fleet Policy** | Reads MDM-delivered configuration and local policy overrides. Determines authority boundaries — what the agent can act on vs. what belongs to MDM. |
| **Reasoning Engine** | Accepts `SystemContext`, returns typed `UpdatePlan`. Implementation is swappable behind a protocol. Never called with raw strings. |
| **Installomator Executor** | Wraps Installomator for assessment (`DEBUG=2`) and execution (`DEBUG=0`) of labeled applications. Owns output parsing. |
| **DirectDownload Executor** | Handles applications not covered by Installomator labels. Downloads, verifies (spctl/codesign), installs. |
| **MDM Executor** | Triggers MDM policy execution rather than acting locally. Used for packages where MDM owns the receipt. |
| **Reporting Layer** | Emits structured telemetry. Supports local logging, Datadog, and a fleet-aggregation endpoint. |

### Domain Model

All components speak in domain types. The reasoning engine never receives raw strings, and the executor never receives free-form LLM output.

```swift
// The complete observable state of a machine at a point in time.
// This is what gets handed to the reasoning engine.
struct SystemContext {
    let hardwareProfile: HardwareProfile
    let installedSoftware: [SoftwareInventory]
    let pendingUpdates: [PendingUpdate]
    let userContext: UserContext
    let fleetPolicy: FleetPolicy?
    let updateHistory: [UpdateRecord]
    let timestamp: Date
}

struct HardwareProfile {
    let architecture: Architecture          // .appleSilicon / .intel
    let osVersion: OperatingSystemVersion
    let availableDiskBytes: Int64
    let physicalMemoryBytes: Int64
    let isManaged: Bool                     // MDM enrollment status
}

// Unified representation regardless of which surface the app came from.
struct SoftwareInventory {
    let appName: String
    let bundleIdentifier: String?
    let installedVersion: String
    let installPath: URL
    let source: SoftwareSource
    let installomatorLabel: String?         // nil if no label match
    let isMDMManaged: Bool
    let hasMASReceipt: Bool
}

enum SoftwareSource {
    case homebrew(formula: String, cask: Bool)
    case macAppStore(appID: Int)
    case installomator(label: String)
    case directDownload
    case npmGlobal(package: String)
    case systemComponent
    case mdmDelivered(policyID: String)
}

struct PendingUpdate {
    let software: SoftwareInventory
    let availableVersion: String
    let source: SoftwareSource
    let installomatorLabel: String?
    let riskLevel: RiskLevel
}

// What the reasoning engine returns.
// Typed, ordered, with explicit deferrals and reasoning.
struct UpdatePlan {
    let actions: [UpdateAction]
    let deferredUpdates: [DeferredUpdate]
    let estimatedDurationSeconds: Int
    let requiresReboot: Bool
    let riskAssessment: RiskLevel
    let userMessage: String?               // natural language summary for notification
}

enum UpdateAction {
    case installomator(label: String, options: InstallomatorOptions)
    case brew(formula: String, cask: Bool)
    case macAppStore(appID: Int, appName: String)
    case npmGlobal(package: String, targetVersion: String)
    case systemUpdate(version: String)
    case directDownload(descriptor: AppDescriptor)
    case mdmTrigger(policyID: String)      // defer to MDM authority
}

struct DeferredUpdate {
    let update: PendingUpdate
    let reason: DeferralReason
    let retryAfter: Date?
}

enum DeferralReason {
    case userInMeeting
    case processorUnderLoad(currentUsage: Double)
    case insufficientDisk(requiredBytes: Int64, availableBytes: Int64)
    case blockingProcessActive(processName: String)
    case mdmOwned                          // MDM manages this package
    case userDeferred                      // user explicitly said not now
    case policyExcluded                    // IT policy excludes this app
    case recentFailure(lastAttempt: Date, exitCode: Int)
}

enum RiskLevel {
    case low       // background, non-critical, no blocking processes
    case medium    // requires quit of running app
    case high      // reboot required or business-critical app
    case critical  // security update, expedited handling
}
```

### Reasoning Engine Abstraction

The protocol is domain-shaped, not LLM-shaped. Each backend translates these calls into whatever its underlying model requires — tool calls, prompt construction, structured output parsing. The agent core never touches prompts or completion APIs directly.

```swift
protocol ReasoningEngine {
    /// Evaluate the full system state and return an ordered update plan.
    func evaluateUpdatePlan(context: SystemContext) async throws -> UpdatePlan

    /// Given a specific failure, determine the most likely cause and remediation.
    func triageFailure(context: SystemContext, failure: UpdateFailure) async throws -> RemediationPlan

    /// Given a pending update and current context, decide whether to defer.
    func assessDeferral(context: SystemContext, update: PendingUpdate) async throws -> DeferralDecision

    /// Produce a user-facing natural language explanation of an agent decision.
    func explainDecision(_ decision: AgentDecision) async throws -> UserFacingExplanation
}

struct UpdateFailure {
    let action: UpdateAction
    let exitCode: Int
    let rawOutput: String
    let systemStateAtFailure: SystemContext
    let attemptNumber: Int
}

struct RemediationPlan {
    let likelyCause: FailureCause
    let canSelfRemediate: Bool
    let remediationActions: [RemediationAction]
    let escalationMessage: String?         // human-readable, sent to IT if escalating
}

enum FailureCause {
    case insufficientDisk
    case networkFailure
    case packageReceiptConflict(packageID: String)
    case quarantineAttribute(path: URL)
    case teamIDMismatch(expected: String, found: String)
    case blockingProcessTimeout(processName: String)
    case dependencyConflict(description: String)
    case unknown(rawOutput: String)
}
```

### Installomator Integration

Installomator participates in two distinct phases of the agent loop:

**Assessment Phase** — `DEBUG=2`, `NOTIFY=silent`

The agent runs Installomator with `DEBUG=2` to determine whether an update is available and what the version delta is, without modifying system state. `DEBUG=2` downloads to a temp directory, detects the installed version, resolves the available version, and checks for blocking processes — but does not install.

**Execution Phase** — `DEBUG=0`

The agent runs Installomator in production mode only after the reasoning engine has produced and approved an update plan.

```
Assessment Phase                         Execution Phase
─────────────────────────────────────    ────────────────────────────────────────
Installomator DEBUG=2 NOTIFY=silent  →   Installomator DEBUG=0 NOTIFY=success
  • resolves downloadURL                   • downloads archive
  • detects installed version              • verifies team ID
  • resolves available version             • handles blocking processes
  • checks blocking processes              • installs
  • does NOT modify system state           • cleans up temp files
  • exits via cleanupAndExit 0            • emits REQ "Installed X, version Y"
```

**Critical Behavioral Note on DEBUG and LOGGING**

When `DEBUG` is non-zero, Installomator unconditionally overrides `LOGGING` to `DEBUG` (line 1483 of the source). This means passing `LOGGING=REQ` alongside `DEBUG=2` has no effect — the argument is trampled. Assessment mode always produces full DEBUG-level output, and the parser must handle this.

The logging level hierarchy is: `DEBUG(0) < INFO(1) < WARN(2) < ERROR(3) < REQ(4)`. REQ is the highest priority and always emits regardless of `LOGGING` setting. It functions as an "always print" marker, not a filter target.

### Inventory Collection

Each software surface has a dedicated collector that implements a common protocol:

```swift
protocol SoftwareCollector {
    var source: SoftwareSource { get }
    func collect() async throws -> [SoftwareInventory]
    func checkForUpdates(for inventory: [SoftwareInventory]) async throws -> [PendingUpdate]
}
```

Collectors implemented at launch:

| Collector | Mechanism | Notes |
|---|---|---|
| `BrewCollector` | `brew info --json=v2` | Handles both formulae and casks |
| `MASCollector` | `mas outdated` | Respects `IGNORE_APP_STORE_APPS` parity with Installomator |
| `InstallomatorCollector` | `DEBUG=2` per label | See Label Resolution section |
| `SystemUpdateCollector` | `softwareupdate --list` | Parses structured output |
| `NpmGlobalCollector` | `npm outdated -g --json` | Scoped to global installs only |
| `DirectAppCollector` | Sparkle feed inspection, mdfind | For apps with no label and no package manager |

### Context Awareness

The context monitor runs independently of the update loop and maintains a continuously-updated `UserContext`. The orchestrator subscribes to state changes rather than polling.

```swift
struct UserContext {
    let currentUser: String?
    let activeMeetingUntil: Date?          // from Calendar via EventKit
    let microphoneInUse: Bool              // from AVAudioSession / CoreAudio
    let externalDisplayConnected: Bool     // presentation mode heuristic
    let doNotDisturbActive: Bool           // from Focus status
    let cpuUsagePercent: Double
    let activeBlockingProcesses: [String]  // cross-referenced against known labels
    let lastUserActivityAt: Date
    let isScreenLocked: Bool
}
```

The reasoning engine receives this as part of `SystemContext`. Scheduling decisions — defer, act now, act at next idle — are made by the reasoning engine with full context, not by hard-coded rules in the daemon.

### Action Execution

The executor layer is the only component with write access to the system. It is deliberately thin — its job is to translate a typed `UpdateAction` into a subprocess call and return a structured result. All judgment about whether to call it comes from upstream.

```swift
protocol AppInstaller {
    func install(_ action: UpdateAction) async throws -> InstallResult
    func canHandle(_ action: UpdateAction) -> Bool
}

struct InstallResult {
    let action: UpdateAction
    let success: Bool
    let exitCode: Int
    let installedVersion: String?
    let duration: TimeInterval
    let rawOutput: String                  // retained for failure triage
}
```

The orchestrator consults `canHandle()` to route each action to the appropriate executor. Priority order:

1. `MDMExecutor` — for any action where `isMDMManaged == true`
2. `InstallomatorExecutor` — for any action with a resolved Installomator label
3. `BrewExecutor` / `MASExecutor` / `NpmExecutor` — for their respective surfaces
4. `DirectDownloadExecutor` — fallback for everything else

### Reporting and Telemetry

The reporting layer emits structured events at each stage of the update lifecycle. Events are typed, not log strings.

```swift
enum AgentEvent {
    case assessmentStarted(labels: [String], timestamp: Date)
    case updatePlanGenerated(plan: UpdatePlan, reasoningBackend: String)
    case updateStarted(action: UpdateAction)
    case updateCompleted(result: InstallResult)
    case updateFailed(result: InstallResult, remediationPlan: RemediationPlan?)
    case updateDeferred(update: PendingUpdate, reason: DeferralReason)
    case userNotified(message: String, action: UpdateAction?)
    case escalationRequired(failure: UpdateFailure, diagnosis: RemediationPlan)
}
```

Supported sinks:

- **Local log** — `/private/var/log/patchd.log`, structured JSON per line
- **Datadog** — compatible with Installomator's existing Datadog integration format for continuity
- **Fleet aggregator** — optional HTTP endpoint for central visibility across the fleet

---

## Installomator Integration Deep Dive

### DEBUG Mode Behavior

Installomator ships with three effective DEBUG states:

| Value | Download Location | Version Check | Blocking Processes | Installs |
|---|---|---|---|---|
| `DEBUG=0` | Temp dir | Yes | Yes | **Yes** |
| `DEBUG=1` (default) | Script directory | **No** | No | No |
| `DEBUG=2` | Temp dir | **Yes** | Yes | No |

For this agent, `DEBUG=1` is never used. `DEBUG=2` is the assessment mode and `DEBUG=0` is the execution mode.

### Output Parsing Strategy

Because `DEBUG != 0` forces `LOGGING=DEBUG`, the assessment parser must handle full DEBUG output and extract only what it needs. The relevant lines are:

```
# Installed version — emitted at INFO level by getAppVersion()
{timestamp} : INFO  : {label} : found app at {path}, version {version}, on versionKey {key}

# Available version — emitted at DEBUG level from label variable assignment
{timestamp} : DEBUG : {label} : appNewVersion={version}

# Blocking process — emitted at INFO level by checkRunningProcesses()
{timestamp} : INFO  : {label} : found blocking process {processName}

# Exit — emitted at REQ level by cleanupAndExit()
{timestamp} : REQ   : {label} : ################## End Installomator, exit code {code}
```

The parser targets these four patterns specifically and discards everything else. It does not attempt to parse the full DEBUG stream generically.

```swift
struct InstallomatorOutputParser {

    struct AssessmentResult {
        let installedVersion: String?
        let availableVersion: String?
        let installedAppPath: URL?
        let blockingProcesses: [String]
        let exitCode: Int
    }

    static let installedVersionPattern  = /found app at (.+), version ([0-9][0-9.]*)/
    static let availableVersionPattern  = /appNewVersion=([0-9][0-9.]*)/
    static let blockingProcessPattern   = /found blocking process (.+)/
    static let exitCodePattern          = /End Installomator, exit code (\d+)/

    func parse(_ output: String) throws -> AssessmentResult {
        var installedVersion: String?
        var installedAppPath: URL?
        var availableVersion: String?
        var blockingProcesses: [String] = []
        var exitCode: Int = -1

        for line in output.components(separatedBy: .newlines) {
            if let match = line.firstMatch(of: Self.installedVersionPattern) {
                installedAppPath = URL(fileURLWithPath: String(match.1))
                installedVersion = String(match.2)
            } else if let match = line.firstMatch(of: Self.availableVersionPattern) {
                availableVersion = String(match.1)
            } else if let match = line.firstMatch(of: Self.blockingProcessPattern) {
                blockingProcesses.append(String(match.1))
            } else if let match = line.firstMatch(of: Self.exitCodePattern) {
                exitCode = Int(match.1) ?? -1
            }
        }

        return AssessmentResult(
            installedVersion: installedVersion,
            availableVersion: availableVersion,
            installedAppPath: installedAppPath,
            blockingProcesses: blockingProcesses,
            exitCode: exitCode
        )
    }
}
```

### Label Resolution

Mapping installed applications to Installomator labels is a non-trivial problem. Several strategies are applied in order:

1. **Bundle identifier lookup** — The label library contains known bundle IDs for most applications. Direct match is the highest-confidence path.

2. **App name normalization** — Strip spaces, lowercase, remove special characters. `"Google Chrome"` → `googlechrome`. This covers the majority of cases.

3. **Variant disambiguation** — Some applications have multiple labels (e.g. `googlechrome` vs `googlechromepkg`, `1password7` vs `1password8`). The resolver checks `hasMASReceipt`, `packageID` from `pkgutil`, and `source` to pick the right variant. Notably, Installomator itself emits REQ-level warnings for deprecated labels (e.g. `googlechrome`, `firefox`) directing callers to use `googlechromepkg` and `firefoxpkg` instead.

4. **MAS receipt detection** — If `Contents/_MASReceipt` exists in the app bundle, Installomator will exit with code 23 ("App previously installed from App Store") unless `IGNORE_APP_STORE_APPS=yes`. The resolver detects this case and routes to `MASExecutor` instead.

5. **Reasoning engine fallback** — Ambiguous cases are passed to the reasoning engine with the candidate label list and available metadata. This is one of the clearest value-adds of the AI layer — resolving the long tail of label ambiguity without hard-coded rules.

The label list in this repository represents Installomator version `10.9beta` (1121 labels as of `2025-12-23`). The resolver is versioned against this snapshot. Label definitions are vendored and updated deliberately rather than tracking upstream HEAD, to ensure parser compatibility.

---

## Reasoning Backends

### Apple Foundation Models

The default backend for Apple Silicon endpoints running macOS 15.1 or later. Uses the on-device model powering Apple Intelligence via the `FoundationModels` framework.

**Strengths:**
- Zero network dependency — reasoning works offline
- Zero per-device inference cost
- Neural Engine execution — negligible thermal and battery impact for a background daemon
- No data egress — eliminates the security and compliance conversation entirely
- Native Swift API with structured output and tool call support

**Limitations:**
- Apple Silicon only — Intel Macs receive no benefit
- macOS 15.1+ required — machines on Sonoma or earlier cannot use this backend
- Model is approximately 3B parameters — capable for structured reasoning and scheduling decisions, limited for deep failure triage involving complex dependency graphs
- No fine-tuning or persistent system prompt — context must be provided per-session
- Context window is constrained — large inventories require chunked evaluation

**Appropriate for:** Scheduling decisions, contextual deferral, user-facing explanations, standard update planning on well-understood software.

### Anthropic API

The high-capability fallback backend. Used when the Foundation Models backend is unavailable (Intel, pre-15.1 macOS) or when failure triage requires deeper reasoning than an on-device model can provide.

**Strengths:**
- Full Claude capability for complex failure triage
- Handles ambiguous dependency conflicts, novel failure modes, and multi-step remediation
- No local hardware requirement

**Limitations:**
- Requires network connectivity
- Per-token cost at scale
- Data governance review required — update metadata and system state leave the device
- Adds latency compared to on-device inference

**Appropriate for:** Deep failure triage, ambiguous label resolution, novel failure modes not covered by on-device model capability.

### Ollama

A local model backend for IT workstations or environments where API egress is prohibited but on-device Foundation Models are not available.

**Strengths:**
- Runs locally, no egress
- Model selection is flexible — larger models available on machines with sufficient RAM
- Works on Intel Macs

**Limitations:**
- Requires Ollama to be installed and running
- Memory and performance impact varies widely by model choice
- Not suitable for general fleet deployment — primarily for IT/engineering machines

**Appropriate for:** IT workstations, security-sensitive environments with API egress restrictions, Intel Macs where more capability than Foundation Models is needed.

### Backend Selection Logic

```swift
struct ReasoningEngineFactory {

    static func preferred(for context: SystemContext) -> any ReasoningEngine {
        // Foundation Models: Apple Silicon + macOS 15.1+
        if context.hardwareProfile.architecture == .appleSilicon,
           context.hardwareProfile.osVersion >= OperatingSystemVersion(majorVersion: 15, minorVersion: 1, patchVersion: 0),
           FoundationModelsEngine.isAvailable {
            return FoundationModelsEngine()
        }

        // Ollama: available locally (IT/engineering opt-in)
        if OllamaEngine.isAvailable, context.fleetPolicy?.preferLocalInference == true {
            return OllamaEngine()
        }

        // Anthropic API: general fallback
        if let apiKey = SecretsManager.shared.anthropicAPIKey {
            return AnthropicAPIEngine(apiKey: apiKey)
        }

        // Rule-based fallback: no AI backend available
        // Operates as a deterministic scheduler — schedules updates during idle,
        // defers during meetings, logs failures without triage.
        return RuleBasedEngine()
    }
}
```

The `RuleBasedEngine` ensures the agent degrades gracefully rather than failing entirely when no reasoning backend is available. It applies hard-coded heuristics for scheduling and escalates all failures to IT without automated triage.

---

## MDM Relationship

The agent is designed to augment MDM, not compete with it. The authority model is explicit:

| Software Category | Authority | Agent Behavior |
|---|---|---|
| MDM-delivered packages (pkgutil receipt owned by MDM policy) | MDM | Agent detects via receipt, triggers `mdmTrigger` action rather than acting directly |
| MAS apps installed via VPP | MDM / MAS | Agent routes to MASExecutor or defers entirely depending on `IGNORE_APP_STORE_APPS` equivalent policy |
| IT-managed apps with Installomator labels | Agent (with MDM policy bounds) | Agent acts directly |
| User-installed apps | Agent | Agent acts directly, respects user deferral |
| System updates | MDM preferred | Agent reads `softwareupdate --list` for visibility, triggers MDM policy for execution |

The fleet policy object delivered via MDM (or local configuration) defines the explicit boundary:

```json
{
  "agentPolicy": {
    "mdmOwnedBundleIDs": [
      "com.microsoft.teams",
      "com.crowdstrike.falcon",
      "com.jamfsoftware.selfservice.mac"
    ],
    "excludedLabels": ["googlechrome", "firefox"],
    "preferredLabels": ["googlechromepkg", "firefoxpkg"],
    "requireApprovalForRiskLevel": "high",
    "maxUpdatesPerSession": 5,
    "maintenanceWindowStart": "22:00",
    "maintenanceWindowEnd": "06:00",
    "allowUserDeferral": true,
    "maxDeferralHours": 72
  }
}
```

---

## Security Model

The daemon runs as root. This is unavoidable for software installation on macOS. The attack surface is managed as follows:

**Execution trust:**
- All Installomator-executed installs are verified via `spctl` and team ID validation before installation — this is Installomator's existing behavior and is preserved.
- Direct download installs perform the same `spctl -a -vv` verification.
- The agent does not execute arbitrary code passed through the reasoning engine output. The reasoning engine returns typed `UpdateAction` values; the executor validates them against the known label list and policy before acting.

**LLM output trust:**
- The reasoning engine protocol returns typed Swift structs, not strings or shell commands. There is no path from LLM text output to direct shell execution.
- `UpdateAction` values are validated against the known Installomator label list before execution — an LLM cannot fabricate a label that doesn't exist.

**Secrets:**
- The Anthropic API key (if used) is stored in the system Keychain, not in configuration files.
- The daemon does not log API keys, download URLs with embedded tokens, or user credentials.

**Data handling:**
- When using the Foundation Models backend, no data leaves the device.
- When using the Anthropic API backend, system metadata (installed software versions, OS version, hardware architecture) is sent. PII (username, hostname) is redacted before transmission. This behavior is configurable via fleet policy.

---

## Repository Structure

```
patchd/
├── Sources/
│   ├── Core/
│   │   ├── Agent/
│   │   │   ├── AgentOrchestrator.swift       # main loop, scheduling
│   │   │   ├── AgentEvent.swift              # typed telemetry events
│   │   │   └── AgentConfiguration.swift      # runtime configuration
│   │   ├── Domain/
│   │   │   ├── SystemContext.swift           # unified state type
│   │   │   ├── UpdatePlan.swift              # plan + action types
│   │   │   ├── SoftwareInventory.swift       # installed software model
│   │   │   ├── FleetPolicy.swift             # MDM/local policy model
│   │   │   └── UpdateRecord.swift            # historical update log
│   │   ├── Inventory/
│   │   │   ├── SoftwareCollector.swift       # protocol
│   │   │   ├── BrewCollector.swift
│   │   │   ├── MASCollector.swift
│   │   │   ├── InstallomatorCollector.swift
│   │   │   ├── SystemUpdateCollector.swift
│   │   │   ├── NpmGlobalCollector.swift
│   │   │   └── DirectAppCollector.swift
│   │   ├── Context/
│   │   │   ├── ContextMonitor.swift          # continuous state observer
│   │   │   ├── CalendarMonitor.swift         # EventKit integration
│   │   │   ├── AudioMonitor.swift            # microphone state
│   │   │   ├── DisplayMonitor.swift          # external display / DND
│   │   │   └── ProcessMonitor.swift          # blocking process detection
│   │   └── Executor/
│   │       ├── AppInstaller.swift            # protocol
│   │       ├── InstallomatorExecutor.swift   # DEBUG=2 assessment + DEBUG=0 execution
│   │       ├── InstallomatorOutputParser.swift
│   │       ├── InstallomatorLabelResolver.swift
│   │       ├── BrewExecutor.swift
│   │       ├── MASExecutor.swift
│   │       ├── NpmExecutor.swift
│   │       ├── DirectDownloadExecutor.swift
│   │       └── MDMExecutor.swift
│   ├── ReasoningEngines/
│   │   ├── ReasoningEngine.swift             # protocol definition
│   │   ├── ReasoningEngineFactory.swift      # backend selection logic
│   │   ├── FoundationModels/
│   │   │   └── FoundationModelsEngine.swift
│   │   ├── Anthropic/
│   │   │   ├── AnthropicAPIEngine.swift
│   │   │   └── AnthropicPromptBuilder.swift  # SystemContext → prompt
│   │   ├── Ollama/
│   │   │   ├── OllamaEngine.swift
│   │   │   └── OllamaPromptBuilder.swift
│   │   └── RuleBased/
│   │       └── RuleBasedEngine.swift         # deterministic fallback
│   ├── Reporting/
│   │   ├── ReportingEngine.swift             # event sink router
│   │   ├── LocalLogSink.swift                # JSON log to disk
│   │   ├── DatadogSink.swift                 # Datadog HTTP intake
│   │   └── FleetAggregatorSink.swift         # central fleet endpoint
│   ├── CLI/
│   │   ├── main.swift                        # debug/admin CLI entry point
│   │   ├── StatusCommand.swift               # show current agent state
│   │   ├── AssessCommand.swift               # run assessment only
│   │   └── PolicyCommand.swift               # show/override fleet policy
│   └── Daemon/
│       └── main.swift                        # LaunchDaemon entry point
├── Tests/
│   ├── CoreTests/
│   ├── InventoryTests/
│   ├── ExecutorTests/
│   │   └── InstallomatorOutputParserTests.swift
│   └── ReasoningEngineTests/
│       └── MockReasoningEngine.swift
├── Config/
│   ├── com.webflow.patchd.plist   # LaunchDaemon plist
│   └── policy.example.json                       # example fleet policy
├── Installomator/
│   ├── version.lock                              # pinned Installomator commit SHA
│   └── Labels.txt                                # vendored label list (1121 labels, v10.9beta)
├── Scripts/
│   ├── install.sh
│   └── uninstall.sh
└── README.md
```

---

## Configuration

The agent reads configuration from `/Library/Preferences/com.webflow.patchd.plist`, which may be delivered and managed via MDM configuration profile.

See `Config/policy.example.json` for a fully annotated example. Key configuration surfaces:

| Key | Type | Default | Description |
|---|---|---|---|
| `preferredReasoningBackend` | String | `auto` | `auto`, `foundationModels`, `anthropic`, `ollama`, `ruleBased` |
| `assessmentIntervalMinutes` | Int | `60` | How often to run the assessment cycle |
| `maintenanceWindowStart` | String | `nil` | HH:MM, 24hr. If set, execution is deferred outside this window |
| `maintenanceWindowEnd` | String | `nil` | HH:MM, 24hr |
| `allowUserDeferral` | Bool | `true` | Whether users can defer updates |
| `maxDeferralHours` | Int | `72` | Maximum cumulative deferral time before update is forced |
| `mdmOwnedBundleIDs` | [String] | `[]` | Apps where MDM policy owns the update — agent defers |
| `excludedLabels` | [String] | `[]` | Installomator labels the agent will not use |
| `preferredLabels` | [String] | `[]` | Label overrides (e.g. force `googlechromepkg` over `googlechrome`) |
| `requireApprovalForRiskLevel` | String | `high` | `low`, `medium`, `high`, `critical` |
| `datadogAPIKey` | String | `nil` | If set, telemetry is forwarded to Datadog |
| `fleetAggregatorURL` | String | `nil` | If set, events are forwarded to this endpoint |
| `redactPIIFromAPIPayloads` | Bool | `true` | Strips hostname/username before sending to Anthropic API |

---

## Requirements

| Requirement | Minimum | Recommended |
|---|---|---|
| macOS | 14.0 (Sonoma) | 15.1+ (Sequoia) |
| Architecture | Intel or Apple Silicon | Apple Silicon (for Foundation Models backend) |
| Swift | 5.10 | 6.0 |
| Xcode | 15.0 | 16.0+ |
| Installomator | 10.5 | Vendored at version.lock |
| MDM | Optional | Recommended for fleet policy delivery |

The Foundation Models reasoning backend requires Apple Silicon and macOS 15.1 or later. On Intel Macs or older operating systems, the agent automatically selects the Ollama or Anthropic API backend per the backend selection logic above.
