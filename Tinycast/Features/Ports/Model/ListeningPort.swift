import Foundation

/// One TCP socket in the listen state, as the kernel reports it for one process.
struct ListeningSocket: Equatable, Sendable {
    let pid: Int32
    let port: UInt16
    /// The bound address in presentation form, such as `127.0.0.1`, `::1` or `0.0.0.0`.
    let address: String
    let executable: String
    /// The process's working directory, or nil when the kernel would not say.
    let directory: String?
}

/// One row of the ports menu: a process's port, with its IPv4 and IPv6 sockets merged.
struct ListeningPort: Equatable, Sendable {
    let pid: Int32
    let port: UInt16
    let addresses: [String]
    let executable: String
    /// The working directory with the home folder as `~`; nil for `/` and the home folder itself.
    let folder: String?
    let directory: String?

    /// A server bound to a wildcard or loopback address answers on `localhost`.
    var host: String {
        guard !addresses.contains(where: ListeningPorts.isLocal), let bound = addresses.first else {
            return "localhost"
        }
        return bound.contains(":") ? "[\(bound)]" : bound
    }

    var address: String { "\(host):\(port)" }

    var url: URL? { URL(string: "http://\(address)") }
}

enum ListeningPorts {
    private static let wildcardAndLoopback: Set = ["0.0.0.0", "::", "127.0.0.1", "::1"]

    static func isLocal(_ address: String) -> Bool { wildcardAndLoopback.contains(address) }

    /// macOS's own listeners, such as AirPlay in ControlCenter or an `ssh` forward, are not projects.
    static func isSystem(executable: String) -> Bool {
        executable.hasPrefix("/System/")
            || (executable.hasPrefix("/usr/") && !executable.hasPrefix("/usr/local/"))
    }

    static func rows(_ sockets: [ListeningSocket], home: String) -> [ListeningPort] {
        let kept = sockets.filter { !isSystem(executable: $0.executable) }
        let groups = Dictionary(grouping: kept) { "\($0.pid):\($0.port)" }
        let rows = groups.values.compactMap { group -> ListeningPort? in
            guard let first = group.first else { return nil }
            var addresses: [String] = []
            for socket in group where !addresses.contains(socket.address) {
                addresses.append(socket.address)
            }
            return ListeningPort(
                pid: first.pid, port: first.port, addresses: addresses.sorted(),
                executable: first.executable,
                folder: first.directory.flatMap { folder($0, home: home) },
                directory: first.directory)
        }
        return rows.sorted { $0.port != $1.port ? $0.port < $1.port : $0.pid < $1.pid }
    }

    /// A daemon started from `/` or a bare shell in the home folder says nothing about a project.
    static func folder(_ directory: String, home: String) -> String? {
        let trimmedHome = home.hasSuffix("/") ? String(home.dropLast()) : home
        guard directory != "/", directory != trimmedHome else { return nil }
        guard directory.hasPrefix(trimmedHome + "/") else { return directory }
        return "~" + directory.dropFirst(trimmedHome.count)
    }
}
