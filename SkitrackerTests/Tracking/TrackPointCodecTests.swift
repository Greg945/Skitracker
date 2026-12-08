import Foundation
import Testing
@testable import Skitracker

struct TrackPointCodecTests {
    @Test func roundTripKeepsValues() {
        var points: [TrackPoint] = []
        for i in 0..<500 {
            let d = Double(i)
            let coordinate = GeoPoint(latitude: 46.98 + d * 1e-5, longitude: 10.31 - d * 1e-5)
            points.append(TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000 + d),
                                     coordinate: coordinate, altitude: 2300 - d * 0.5,
                                     speed: Double(i % 20), horizontalAccuracy: 4.5))
        }
        let data = TrackPointCodec.encode(points)
        #expect(data.count == 1 + points.count * TrackPointCodec.bytesPerPoint)
        let decoded = TrackPointCodec.decode(data)
        #expect(decoded.count == points.count)
        for (a, b) in zip(points, decoded) {
            #expect(a.timestamp == b.timestamp)
            #expect(a.coordinate == b.coordinate)
            #expect(abs(a.altitude - b.altitude) < 0.01)
            #expect(abs(a.speed - b.speed) < 0.001)
        }
    }

    @Test func motionValuesRoundTripInVersion2() {
        let t = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let points = [
            TrackPoint(timestamp: t, coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: 2000, speed: 12,
                       horizontalAccuracy: 4, motion: PointMotion(yawRate: -0.75, turnSwitches: 2, maxG: 1.6, airtime: 0.48)),
            TrackPoint(timestamp: t + 1, coordinate: GeoPoint(latitude: 47, longitude: 10.3001), altitude: 1999,
                       speed: 12, horizontalAccuracy: 4),
        ]
        let data = TrackPointCodec.encode(points)
        #expect(data.first == TrackPointCodec.motionVersion)
        #expect(data.count == 1 + 2 * TrackPointCodec.bytesPerMotionPoint)
        let decoded = TrackPointCodec.decode(data)
        let m = decoded[0].motion
        #expect(m?.turnSwitches == 2)
        #expect(abs((m?.yawRate ?? 0) + 0.75) < 1e-5)
        #expect(abs((m?.airtime ?? 0) - 0.48) < 1e-5)
        #expect(decoded[1].motion == nil)
        #expect(decoded[1].coordinate == points[1].coordinate)
        // Ohne Bewegungswerte bleibt es beim alten, kleineren Format.
        let plain = points.map { var p = $0; p.motion = nil; return p }
        #expect(TrackPointCodec.encode(plain).first == TrackPointCodec.version)
    }

    @Test func unknownVersionDecodesToEmpty() {
        #expect(TrackPointCodec.decode(Data([99, 1, 2, 3])).isEmpty)
        #expect(TrackPointCodec.decode(Data()).isEmpty)
    }
}
