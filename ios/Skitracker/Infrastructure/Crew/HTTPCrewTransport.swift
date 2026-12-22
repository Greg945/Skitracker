import Foundation
import UIKit

/// Spricht mit dem Crew-Server. Eigene Sitzung ohne Cookies und Zwischenspeicher; im Funkloch schnell aufgeben,
/// der nächste Versuch kommt ohnehin.
nonisolated struct HTTPCrewTransport: CrewTransport {
    let server: URL
    private let session: URLSession

    init(server: URL = CrewServer.url) {
        self.server = server
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12
        c.timeoutIntervalForResource = 20
        c.waitsForConnectivity = false
        c.httpShouldSetCookies = false
        c.urlCache = nil
        session = URLSession(configuration: c)
    }

    func send(_ method: String, _ path: String, authorization: String, body: Data?) async throws -> (status: Int, data: Data) {
        var request = URLRequest(url: server.appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        // DEVICE-VERIFY: Im Hintergrund hält der Standort die App wach; das hier überbrückt den Moment, in dem iOS sie anhält.
        let task = await UIApplication.shared.beginBackgroundTask(withName: "crew-sync")
        defer { Task { @MainActor in UIApplication.shared.endBackgroundTask(task) } }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (http.statusCode, data)
    }
}
