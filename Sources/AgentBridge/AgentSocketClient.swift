import Darwin
import Foundation

package enum AgentSocketPath {
    package static let socket = "agents.sock"
    package static let lock = "agents.lock"

    package static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NotchLoft/Agents")
    }

    package static func withAddress<R>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
}

/// L'autre bout : dépose un message et s'en va. Si NotchLoft n'écoute pas, l'agent n'attend pas.
package enum AgentSocketClient {
    @discardableResult
    package static func send(_ data: Data, to directory: URL = AgentSocketPath.defaultDirectory) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var limit = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        let path = directory.appendingPathComponent(AgentSocketPath.socket).path
        guard AgentSocketPath.withAddress(path, { connect(fd, $0, $1) }) == 0 else { return false }
        return data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == data.count
    }
}
