import Foundation

/// So viel muss man zur Uhr dieses Handys addieren, um die echte Uhrzeit zu bekommen. Zeiten in Sekunden.
nonisolated struct ClockOffset: Codable, Hashable, Sendable {
    var offset: Double
    var uncertainty: Double
    var measuredAt: Double
}

/// Vergleicht die Handyuhr mit einem Zeitserver (SNTP, RFC 4330). Zwei Handys, die das beide tun, haben dieselbe Uhr,
/// auch wenn sie sich nie direkt sehen. Hier nur das Format, das Netz macht `ClockProbe`.
nonisolated enum ClockSync {
    static let host = "time.google.com"
    static let port: UInt16 = 123
    static let packetSize = 48
    static let samples = 6
    /// Darüber taugt die Messung nicht, s.
    static let maxRoundTrip = 1.5
    /// Sekunden zwischen 1900 (NTP) und 1970.
    private static let epoch = 2_208_988_800.0

    /// Anfrage mit der Sendezeit `now`; der Server schickt sie zurück, daran erkennt man die eigene Antwort.
    static func request(now: Double) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: packetSize)
        b[0] = 0x23
        writeTime(&b, at: 40, now)
        return b
    }

    /// Wertet eine Antwort aus: `sent` und `received` sind Zeiten dieses Handys. nil = unbrauchbar.
    static func evaluate(request: [UInt8], reply: [UInt8], sent: Double, received: Double) -> ClockOffset? {
        guard reply.count >= packetSize, reply[0] & 7 == 4, reply[0] >> 6 != 3, (1...15).contains(reply[1]),
              Array(reply[24..<32]) == Array(request[40..<48]) else { return nil }
        let serverIn = readTime(reply, at: 32), serverOut = readTime(reply, at: 40)
        let trip = (received - sent) - (serverOut - serverIn)
        guard serverIn > 0, serverOut >= serverIn, trip >= 0, trip <= maxRoundTrip else { return nil }
        return ClockOffset(offset: ((serverIn - sent) + (serverOut - received)) / 2, uncertainty: trip / 2, measuredAt: received)
    }

    /// Die Messung mit dem kürzesten Weg ist die genaueste.
    static func best(_ samples: [ClockOffset]) -> ClockOffset? { samples.min { $0.uncertainty < $1.uncertainty } }

    static func writeTime(_ b: inout [UInt8], at: Int, _ time: Double) {
        let whole = time.rounded(.down)
        let seconds = UInt64(whole + epoch) & 0xFFFF_FFFF
        let fraction = min(UInt64((time - whole) * 4_294_967_296), 0xFFFF_FFFF)
        for i in 0..<4 {
            b[at + i] = UInt8(truncatingIfNeeded: seconds >> UInt64(24 - 8 * i))
            b[at + 4 + i] = UInt8(truncatingIfNeeded: fraction >> UInt64(24 - 8 * i))
        }
    }

    static func readTime(_ b: [UInt8], at: Int) -> Double {
        var s: UInt64 = 0, f: UInt64 = 0
        for i in 0..<4 { s = s << 8 | UInt64(b[at + i]); f = f << 8 | UInt64(b[at + 4 + i]) }
        if s == 0, f == 0 { return 0 }
        if s < 0x8000_0000 { s += 0x1_0000_0000 }   // ab 2036 beginnt die Zählung von vorne
        return Double(s) - epoch + Double(f) / 4_294_967_296
    }
}

/// Wann ein Video wirklich begonnen hat: Die Kamera sagt unterwegs, wie viel sie schon aufgenommen hat. Diese Angabe hinkt etwas nach,
/// eilt aber nie voraus; die früheste daraus errechnete Startzeit stimmt deshalb am besten.
nonisolated struct StartEstimator: Sendable {
    private(set) var start: Double?

    mutating func add(now: Double, recorded: Double) {
        guard recorded > 0, recorded.isFinite else { return }
        start = min(start ?? .infinity, now - recorded)
    }
}
