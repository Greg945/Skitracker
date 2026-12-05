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

    @Test func unknownVersionDecodesToEmpty() {
        #expect(TrackPointCodec.decode(Data([99, 1, 2, 3])).isEmpty)
        #expect(TrackPointCodec.decode(Data()).isEmpty)
    }
}
