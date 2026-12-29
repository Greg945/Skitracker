import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Fragt den Zeitserver (UDP) mehrmals und behält die genaueste Antwort. Rechnung in `ClockSync`.
nonisolated enum ClockProbe {
    /// nil = kein Netz oder keine Antwort.
    static func measure(host: String = ClockSync.host, port: UInt16 = ClockSync.port) async -> ClockOffset? {
        await Task.detached(priority: .userInitiated) { blocking(host: host, port: port) }.value
    }

    private static func blocking(host: String, port: UInt16) -> ClockOffset? {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Darwin)
        hints.ai_socktype = SOCK_DGRAM
        #else
        hints.ai_socktype = Int32(SOCK_DGRAM.rawValue)
        #endif
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &list) == 0, let first = list else { return nil }
        defer { freeaddrinfo(list) }
        var next: UnsafeMutablePointer<addrinfo>? = first
        // Manche Netze haben eine IPv6-Adresse ohne Weg nach draußen: der Reihe nach probieren
        while let info = next {
            if let best = ask(info.pointee) { return best }
            next = info.pointee.ai_next
        }
        return nil
    }

    private static func ask(_ info: addrinfo) -> ClockOffset? {
        let handle = socket(info.ai_family, info.ai_socktype, info.ai_protocol)
        guard handle >= 0 else { return nil }
        defer { close(handle) }
        var wait = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(handle, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        guard connect(handle, info.ai_addr, info.ai_addrlen) == 0 else { return nil }
        var found: [ClockOffset] = []
        var failures = 0
        while found.count < ClockSync.samples, failures < 2 {
            let sent = Date().timeIntervalSince1970
            let started = DispatchTime.now().uptimeNanoseconds
            let request = ClockSync.request(now: sent)
            var reply = [UInt8](repeating: 0, count: ClockSync.packetSize)
            let ok = send(handle, request, request.count, 0) == request.count && recv(handle, &reply, reply.count, 0) >= ClockSync.packetSize
            // Laufzeit mit der gleichmäßigen Uhr messen, nicht mit der verstellbaren
            let received = sent + Double(DispatchTime.now().uptimeNanoseconds - started) / 1e9
            if ok, let offset = ClockSync.evaluate(request: request, reply: reply, sent: sent, received: received) { found.append(offset) } else { failures += 1 }
        }
        return ClockSync.best(found)
    }
}
