import AppKit

/// Stops a second copy of the bundled app, which would add a second menu bar item.
enum SingleInstance {
    struct Instance: Equatable {
        let processIdentifier: pid_t
        let bundlePath: String?
    }

    /// Another running copy, if any. Unbundled binaries have no bundle identifier and are never checked.
    static func otherInstance(
        bundleIdentifier: String?,
        currentProcessIdentifier: pid_t,
        running: (String) -> [Instance]
    ) -> Instance? {
        guard let bundleIdentifier else { return nil }
        return running(bundleIdentifier).first { $0.processIdentifier != currentProcessIdentifier }
    }

    static func runningApplications(bundleIdentifier: String) -> [Instance] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated }
            .map { Instance(processIdentifier: $0.processIdentifier, bundlePath: $0.bundleURL?.path) }
    }
}
