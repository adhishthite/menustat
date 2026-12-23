import Foundation
import IOKit

struct CoreCluster: Sendable, Equatable {
    let logicalID: Int
    /// Raw device-tree `cluster-type`, for example "E" or "P".
    let clusterType: String
}

protocol CoreClusterReading {
    /// `IODeviceTree:/cpus`. Empty if the lookup fails.
    func clusters() -> [CoreCluster]
}

struct LiveCoreClusters: CoreClusterReading {
    func clusters() -> [CoreCluster] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [] }
        defer { IOObjectRelease(cpus) }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var clusters: [CoreCluster] = []
        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            // `reg` is a physical ID. It is enough as a fallback because callers use only the order.
            guard let logicalID = integer("logical-cpu-id", of: child) ?? integer("reg", of: child),
                  let clusterType = string("cluster-type", of: child)
            else { continue }
            clusters.append(CoreCluster(logicalID: logicalID, clusterType: clusterType))
        }
        return clusters
    }

    private func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// The device tree stores numbers as `CFNumber` or as little-endian data.
    private func integer(_ key: String, of entry: io_registry_entry_t) -> Int? {
        switch property(key, of: entry) {
        case let number as NSNumber: number.intValue
        case let data as Data where (1...4).contains(data.count): data.reversed().reduce(0) { $0 << 8 | Int($1) }
        default: nil
        }
    }

    private func string(_ key: String, of entry: io_registry_entry_t) -> String? {
        switch property(key, of: entry) {
        case let string as String: string
        case let data as Data: String(nulTerminated: data)
        default: nil
        }
    }
}
