import Foundation

/// The complete set of things the root helper will do. It takes no other input.
public enum HelperCommand: String { case block, unblock, status }

public enum HelperPaths {
    public static let label = "com.pislop.bigbrother.helper"
    public static let socket = "/var/run/com.pislop.bigbrother.helper.sock"
    public static let state = "/Library/Application Support/com.pislop.bigbrother/blocked"
}

public func unixAddress(_ path: String) -> sockaddr_un {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &a.sun_path) { buf in
        buf.copyBytes(from: path.utf8.prefix(buf.count - 1))
    }
    return a
}

public func withSockaddr<T>(_ a: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
    withUnsafePointer(to: &a) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
}

public func setTimeouts(_ fd: Int32, seconds: Int) {
    var tv = timeval(tv_sec: seconds, tv_usec: 0)
    let size = socklen_t(MemoryLayout<timeval>.size)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, size)
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, size)
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
}
