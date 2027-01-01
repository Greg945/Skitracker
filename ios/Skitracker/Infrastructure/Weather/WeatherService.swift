import Foundation
import Observation

/// Lädt das Wetter (höchstens stündlich) und hält die letzte Antwort auf der Platte,
/// damit es auch ohne Netz angezeigt wird. Schickt nur die Koordinaten des Skigebiets,
/// nie den eigenen Standort.
@Observable
final class WeatherService {
    private(set) var weather: ResortWeather?
    private(set) var loading = false
    private(set) var errorMessage: String?

    @ObservationIgnored private let points: WeatherPoints?
    @ObservationIgnored private let cacheURL: URL?
    @ObservationIgnored private let session: URLSession
    static let maxAge: TimeInterval = 3600

    init(points: WeatherPoints?, cacheURL: URL? = WeatherService.defaultCacheURL, session: URLSession = .shared,
         sample: Bool = ProcessInfo.processInfo.arguments.contains("-weatherSample")) {
        self.points = points
        self.cacheURL = sample ? nil : cacheURL
        self.session = session
        if sample {
            weather = try? OpenMeteo.parse(Data(WeatherSample.json.utf8), fetched: .now)
            weather?.summit.hours = WeatherSample.hours()
            weather?.summit.days = WeatherSample.days(weather?.summit.days ?? [])
        } else if let cacheURL, let data = try? Data(contentsOf: cacheURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            weather = try? decoder.decode(ResortWeather.self, from: data)
        }
    }

    static var defaultCacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appending(path: "weather.json")
    }

    var isAvailable: Bool { points != nil }

    /// Neu laden, wenn älter als eine Stunde (oder `force`).
    func refresh(force: Bool = false) async {
        guard let points, cacheURL != nil, !loading else { return }
        if !force, let w = weather, Date.now.timeIntervalSince(w.fetched) < Self.maxAge { return }
        loading = true
        defer { loading = false }
        do {
            var request = URLRequest(url: OpenMeteo.url(for: points))
            request.timeoutInterval = 15
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let w = try OpenMeteo.parse(data)
            weather = w
            errorMessage = nil
            if let cacheURL {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                try? encoder.encode(w).write(to: cacheURL, options: .atomic)
            }
        } catch {
            errorMessage = weather == nil ? "Wetter nicht verfügbar (kein Netz?)" : nil
        }
    }
}
