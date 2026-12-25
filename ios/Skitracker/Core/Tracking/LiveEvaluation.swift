import Foundation

/// Was „Heute“ während der Aufnahme aus den Punkten des Tages braucht: Abschnitte, Stand im Lift, Piste von jetzt.
/// Reine Werte, damit es auch neben dem Hauptthread laufen kann.
nonisolated struct LiveEvaluation: Sendable {
    var tuning: SegmentTuning
    var downhill: DownhillRides?
    var stops: LiftStops?
    var progress: LiftProgress?
    var matcher: MapMatcher?

    struct Result: Sendable {
        var segments: [Segment]
        var lift: LiftProgress.Status?
        var piste: String?
    }

    func run(_ points: [TrackPoint]) -> Result {
        let segments = DayAnalyzer.liveSegments(points, tuning: tuning, downhill: downhill, stops: stops)
        let lift = progress?.status(points, segments: segments)
        return Result(segments: segments, lift: lift, piste: lift == nil ? matcher?.currentPiste(points, segments: segments) : nil)
    }
}
