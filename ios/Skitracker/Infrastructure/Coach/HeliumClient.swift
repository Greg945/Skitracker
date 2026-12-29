import Foundation

/// Schickt Video, Diagramm und Messwerte an Gemini Helium. Der Schlüssel steht nur im Kopf der Anfrage, nie in der Adresse.
nonisolated struct HeliumClient: Sendable {
    enum Step: Sendable { case upload, processing, thinking }

    let key: String
    var base = Helium.base
    private let session: URLSession

    init(key: String, base: String = Helium.base) {
        self.key = key
        self.base = base
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 420   // Gemini antwortet erst, wenn es fertig ist
        c.timeoutIntervalForResource = 900
        c.waitsForConnectivity = false
        c.httpShouldSetCookies = false
        c.urlCache = nil
        session = URLSession(configuration: c)
    }

    func analyze(video: URL, chart: Data?, data: RideData, context: CoachContext, duration: Double, onStep: @MainActor (Step) -> Void) async throws -> CoachReport {
        do {
            await onStep(.upload)
            var file = try await upload(video)
            guard let name = file["name"] as? String else { throw HeliumError("Google hat das Video nicht angenommen.") }
            do {
                await onStep(.processing)
                let started = Date.now
                while file["state"] as? String != "ACTIVE" {
                    if file["state"] as? String == "FAILED" { throw HeliumError("Google konnte das Video nicht lesen.") }
                    if Date.now.timeIntervalSince(started) > 180 { throw HeliumError("Google braucht zu lange für das Video. Versuch es später noch einmal.") }
                    try await Task.sleep(for: .seconds(2))
                    file = try Self.object(try await call("GET", "\(base)/v1beta/\(name)").data)
                }
                guard let uri = file["uri"] as? String else { throw HeliumError("Google hat das Video nicht angenommen.") }
                await onStep(.thinking)
                let body = try Helium.request(videoURI: uri, chartPNG: chart, prompt: Helium.prompt(data: data, context: context, duration: duration), snowboard: context.snowboard)
                let answer = try await call("POST", "\(base)/v1beta/interactions", body: body, headers: ["Content-Type": "application/json"])
                let report = try Helium.parse(answer.data, duration: duration)
                await remove(name)
                return report
            } catch {
                await remove(name)
                throw error
            }
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw HeliumError("Keine Verbindung zu Google. Prüf das Internet und versuch es noch einmal.")
        }
    }

    /// Das Video nicht die vollen 48 Stunden bei Google liegen lassen, auch nicht nach „Abbrechen“ (daher eine eigene Aufgabe).
    private func remove(_ name: String) async {
        let client = self
        await Task.detached { _ = try? await client.call("DELETE", "\(client.base)/v1beta/\(name)") }.value
    }

    private func upload(_ video: URL) async throws -> [String: Any] {
        let size = (try FileManager.default.attributesOfItem(atPath: video.path)[.size] as? NSNumber)?.intValue ?? 0
        let start = try await call("POST", "\(base)/upload/v1beta/files", body: Data(#"{"file":{"display_name":"clip"}}"#.utf8), headers: [
            "Content-Type": "application/json", "X-Goog-Upload-Protocol": "resumable", "X-Goog-Upload-Command": "start",
            "X-Goog-Upload-Header-Content-Length": String(size), "X-Goog-Upload-Header-Content-Type": "video/mp4",
        ])
        guard let target = start.response.value(forHTTPHeaderField: "X-Goog-Upload-URL") else { throw HeliumError("Google hat das Video nicht angenommen.") }
        let reply = try await call("POST", target, headers: ["X-Goog-Upload-Offset": "0", "X-Goog-Upload-Command": "upload, finalize"], file: video)
        guard let file = try Self.object(reply.data)["file"] as? [String: Any] else { throw HeliumError("Google hat das Video nicht angenommen.") }
        return file
    }

    private func call(_ method: String, _ address: String, body: Data? = nil, headers: [String: String] = [:], file: URL? = nil) async throws -> (data: Data, response: HTTPURLResponse) {
        guard let url = URL(string: address) else { throw HeliumError("Google hat das Video nicht angenommen.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let data: Data, response: URLResponse
        if let file {
            (data, response) = try await session.upload(for: request, fromFile: file)
        } else {
            request.httpBody = body
            (data, response) = try await session.data(for: request)
        }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else { throw HeliumError(Helium.failure(status: http.statusCode, body: data)) }
        return (data, http)
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw HeliumError("Die Antwort von Google war nicht lesbar.") }
        return o
    }
}
