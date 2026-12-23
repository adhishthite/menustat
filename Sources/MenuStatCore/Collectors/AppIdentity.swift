import Darwin

/// Groups processes into apps: outermost `.app` bundle, then executable path, process name and PID.
enum AppIdentity {
    struct Identity: Equatable {
        let id: String
        let name: String
        /// The bundle path for an app, the executable path otherwise, or `nil` if the path is unknown.
        let path: String?
    }

    static func identity(pid: pid_t, path: String?, processName: String?) -> Identity {
        if let path, !path.isEmpty {
            let components = path.split(separator: "/").filter { $0 != "." }
            if let bundle = outermostBundle(in: components) {
                let bundlePath = (path.hasPrefix("/") ? "/" : "") + components[...bundle].joined(separator: "/")
                return Identity(id: "app:\(bundlePath)", name: String(components[bundle].dropLast(4)), path: bundlePath)
            }
            if let executable = components.last {
                return Identity(id: "exec:\(path)", name: String(executable), path: path)
            }
        }
        if let processName, !processName.isEmpty {
            return Identity(id: "name:\(processName)", name: processName, path: nil)
        }
        return Identity(id: "pid:\(pid)", name: "Process \(pid)", path: nil)
    }

    /// A `.app` directory counts only if it holds `Contents` or the executable itself.
    /// A source folder such as `my.app/src` is not a bundle.
    private static func outermostBundle(in components: [Substring]) -> Int? {
        components.indices.dropLast().first { index in
            let component = components[index]
            guard component.hasSuffix(".app"), component.count > 4 else { return false }
            return components[index + 1] == "Contents" || index + 2 == components.count
        }
    }
}
