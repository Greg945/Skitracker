import Foundation

/// Bringt verschlüsselte Clip-Stücke zum Crew-Server und zurück. Ein Stück hat 1 MiB, das darf am Berg dauern.
nonisolated struct HTTPClipTransport: ClipTransport {
    let server: URL
    private let session: URLSession

    init(server: URL = CrewServer.url) {
        self.server = server
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 180
        c.waitsForConnectivity = false
        c.httpShouldSetCookies = false
        c.urlCache = nil
        session = URLSession(configuration: c)
    }

    func send(_ method: String, _ path: String, authorization: String, body: Data?, json: Bool) async throws -> (status: Int, data: Data) {
        var request = URLRequest(url: server.appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue(json ? "application/json" : "application/octet-stream", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (http.statusCode, data)
    }
}
