import Darwin
import Foundation

/// Lists the TCP sockets in the listen state that the user's own processes hold.
enum PortScanner {
    /// One pass over every process's descriptors takes about 5 ms, so a menu can scan on open.
    nonisolated static func scan() -> [ListeningSocket] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let found = pids.withUnsafeMutableBytes {
            proc_listallpids($0.baseAddress, Int32($0.count))
        }
        guard found > 0 else { return [] }
        let user = getuid()
        return pids.prefix(Int(found)).flatMap { pid -> [ListeningSocket] in
            guard pid > 0, owner(of: pid) == user else { return [] }
            let sockets = listeningSockets(of: pid)
            guard !sockets.isEmpty else { return [] }
            let executable = path(of: pid)
            let directory = workingDirectory(of: pid)
            return sockets.map {
                ListeningSocket(
                    pid: pid, port: $0.port, address: $0.address, executable: executable,
                    directory: directory)
            }
        }
    }

    /// False once the process has exited, or its pid now belongs to a process without that port.
    nonisolated static func holds(_ port: ListeningPort) -> Bool {
        path(of: port.pid) == port.executable
            && listeningSockets(of: port.pid).contains { $0.port == port.port }
    }

    private nonisolated static func owner(of pid: pid_t) -> uid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info.pbi_uid
    }

    private nonisolated static func listeningSockets(
        of pid: pid_t
    ) -> [(port: UInt16, address: String)] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        // Headroom for descriptors opened between the two calls.
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 16)
        let filled = descriptors.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        guard filled > 0 else { return [] }
        return descriptors.prefix(Int(filled) / stride).compactMap { descriptor in
            guard descriptor.proc_fdtype == PROX_FDTYPE_SOCKET else { return nil }
            return listening(pid: pid, fd: descriptor.proc_fd)
        }
    }

    private nonisolated static func listening(
        pid: pid_t, fd: Int32
    ) -> (port: UInt16, address: String)? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.stride)
        guard proc_pidfdinfo(pid, fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
            info.psi.soi_kind == SOCKINFO_TCP,
            info.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
        else { return nil }
        let endpoint = info.psi.soi_proto.pri_tcp.tcpsi_ini
        // The kernel stores the port in network byte order in the low half of an Int32.
        let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: endpoint.insi_lport))
        var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let length = socklen_t(text.count)
        let written: UnsafePointer<CChar>?
        if info.psi.soi_family == AF_INET {
            var address = endpoint.insi_laddr.ina_46.i46a_addr4
            written = inet_ntop(AF_INET, &address, &text, length)
        } else {
            var address = endpoint.insi_laddr.ina_6
            written = inet_ntop(AF_INET6, &address, &text, length)
        }
        guard written != nil else { return nil }
        return (port, string(from: text))
    }

    private nonisolated static func path(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return "" }
        return string(from: buffer)
    }

    private nonisolated static func workingDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            String(bytes: raw.prefix { $0 != 0 }, encoding: .utf8)
        }
        return path?.isEmpty == false ? path : nil
    }

    private nonisolated static func string(from buffer: [CChar]) -> String {
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(bytes: bytes, encoding: .utf8) ?? ""
    }
}
