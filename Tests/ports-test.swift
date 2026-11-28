import Foundation

/// The ports menu's rules: which listeners show, how sockets merge, and the address each one opens.
@main
@MainActor
struct PortsTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: Bool, _ message: String) {
        if condition {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        merging()
        hosts()
        folders()
        scan()
        print("\(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func socket(
        _ pid: Int32, _ port: UInt16, _ address: String, executable: String = "/opt/bin/node",
        directory: String? = "/Users/me/dev/shop"
    ) -> ListeningSocket {
        ListeningSocket(
            pid: pid, port: port, address: address, executable: executable, directory: directory)
    }

    static func merging() {
        let rows = ListeningPorts.rows(
            [
                socket(10, 5432, "::1"), socket(10, 5432, "127.0.0.1"), socket(20, 3000, "::1"),
                socket(30, 5000, "0.0.0.0", executable: "/System/Library/CoreServices/ControlCenter"),
                socket(40, 50848, "127.0.0.1", executable: "/usr/bin/ssh"),
                socket(50, 8080, "127.0.0.1", executable: "/usr/local/bin/caddy"),
            ], home: "/Users/me")
        expect(rows.map(\.port) == [3000, 5432, 8080], "rows sort by port, and system listeners hide")
        expect(rows[1].addresses == ["127.0.0.1", "::1"], "one pid's IPv4 and IPv6 sockets merge")
        expect(rows.contains { $0.executable == "/usr/local/bin/caddy" }, "/usr/local is not system")

        let split = ListeningPorts.rows([socket(1, 80, "::"), socket(2, 80, "::")], home: "/Users/me")
        expect(split.count == 2, "two processes on one port stay two rows")
    }

    static func hosts() {
        func port(_ addresses: [String]) -> ListeningPort {
            ListeningPort(
                pid: 1, port: 3000, addresses: addresses, executable: "", folder: nil,
                directory: nil)
        }
        expect(port(["0.0.0.0", "::"]).address == "localhost:3000", "a wildcard opens localhost")
        expect(port(["::1"]).url?.absoluteString == "http://localhost:3000", "loopback opens localhost")
        expect(port(["192.168.1.5"]).address == "192.168.1.5:3000", "a bound LAN address is used")
        expect(port(["fe80::1"]).address == "[fe80::1]:3000", "an IPv6 address takes brackets")
        expect(
            port(["127.0.0.1", "192.168.1.5"]).address == "localhost:3000",
            "any loopback socket means localhost answers")
    }

    static func folders() {
        expect(ListeningPorts.folder("/", home: "/Users/me") == nil, "a daemon in / has no folder")
        expect(ListeningPorts.folder("/Users/me", home: "/Users/me/") == nil, "nor does a bare home")
        expect(ListeningPorts.folder("/Users/me/dev/shop", home: "/Users/me") == "~/dev/shop", "home is ~")
        expect(ListeningPorts.folder("/Users/meg/x", home: "/Users/me") == "/Users/meg/x", "~ needs a slash")
        expect(ListeningPorts.folder("/opt/var", home: "/Users/me") == "/opt/var", "others stay whole")
    }

    /// A port this harness opens must come back from the real scan, with the harness's own pid.
    static func scan() {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(fd, generic, length) == 0 && listen(fd, 1) == 0
                    && getsockname(fd, generic, &length) == 0
            }
        }
        expect(bound, "the harness can open a listening socket")
        let port = UInt16(bigEndian: address.sin_port)
        let mine = PortScanner.scan().filter { $0.pid == getpid() }
        expect(
            mine.contains { $0.port == port && $0.address == "127.0.0.1" },
            "the scan reports the harness's own port \(port) on 127.0.0.1")
        let row = ListeningPorts.rows(mine, home: NSHomeDirectory()).first { $0.port == port }
        expect(row.map(PortScanner.holds) == true, "a port still open is still held")
        close(fd)
        expect(row.map(PortScanner.holds) == false, "a closed port is no longer held")
    }
}
