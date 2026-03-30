import Foundation
import Core

// MARK: - Software Collector Protocol

/// Each software surface implements this protocol.
/// Collectors are pure read operations — they never modify system state.
public protocol SoftwareCollector: Sendable {

    /// The surface this collector is responsible for.
    var source: SoftwareSource { get }

    /// Collect all installed software from this surface.
    func collect() async throws -> [SoftwareInventory]

    /// Check for available updates for the given inventory items.
    /// Default implementation calls collect() and compares versions.
    func checkForUpdates(for inventory: [SoftwareInventory]) async throws -> [PendingUpdate]
}

// MARK: - Collector Registry

/// Manages the set of active collectors and aggregates their results.
public actor CollectorRegistry {

    private let collectors: [any SoftwareCollector]

    public init(collectors: [any SoftwareCollector]) {
        self.collectors = collectors
    }

    /// Run all collectors concurrently and return unified inventory.
    public func collectAll() async -> [SoftwareInventory] {
        await withTaskGroup(of: [SoftwareInventory].self) { group in
            for collector in collectors {
                group.addTask {
                    do {
                        return try await collector.collect()
                    } catch {
                        // Individual collector failure is non-fatal.
                        // Log and continue — partial inventory is better than none.
                        return []
                    }
                }
            }
            var all: [SoftwareInventory] = []
            for await result in group {
                all.append(contentsOf: result)
            }
            return all
        }
    }

    /// Run all collectors concurrently and return pending updates.
    public func checkAllForUpdates() async -> [PendingUpdate] {
        let inventory = await collectAll()
        return await withTaskGroup(of: [PendingUpdate].self) { group in
            for collector in collectors {
                let collectorInventory = inventory.filter { item in
                    // Route each inventory item to its source collector
                    type(of: collector).handles(source: item.source)
                }
                guard !collectorInventory.isEmpty else { continue }
                group.addTask {
                    do {
                        return try await collector.checkForUpdates(for: collectorInventory)
                    } catch {
                        return []
                    }
                }
            }
            var all: [PendingUpdate] = []
            for await result in group {
                all.append(contentsOf: result)
            }
            return all
        }
    }
}

// MARK: - Protocol Extension

extension SoftwareCollector {
    /// Whether this collector handles a given software source.
    /// Used by CollectorRegistry for routing.
    static func handles(source: SoftwareSource) -> Bool { false }
}
