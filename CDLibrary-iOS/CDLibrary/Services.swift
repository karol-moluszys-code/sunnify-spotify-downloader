import Foundation
import Combine
import Security

enum SharedLinkInbox {
    static let appGroup = "group.com.example.CDLibrary"
    static let pendingURLsKey = "pendingSpotifyURLs"
}

enum APIError: LocalizedError {
    case invalidURL
    case badResponse
    case http(Int, String)
    case missingConfiguration

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Nieprawidłowy adres serwera lub link Spotify."
        case .badResponse: return "Nieprawidłowa odpowiedź serwera."
        case .http(let code, let body): return "Błąd HTTP \(code): \(body)"
        case .missingConfiguration: return "Uzupełnij adres serwera w Ustawieniach."
        }
    }
}

actor MusicBrainzRequestGate {
    static let shared = MusicBrainzRequestGate()
    private var nextRequestAt = Date.distantPast

    func waitForSlot() async {
        let now = Date()
        let reservedSlot = max(now, nextRequestAt)
        nextRequestAt = reservedSlot.addingTimeInterval(1)
        let delay = reservedSlot.timeIntervalSince(now)
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
    }
}

struct MusicBrainzService {
    func search(barcode: String) async throws -> [MusicBrainzRelease] {
        var components = URLComponents(string: "https://musicbrainz.org/ws/2/release/")!
        components.queryItems = [
            URLQueryItem(name: "query", value: "barcode:\(barcode)"),
            URLQueryItem(name: "fmt", value: "json"),
            URLQueryItem(name: "limit", value: "15")
        ]
        guard let url = components.url else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue(
            "CDLibrary/1.2 (https://github.com/karol-moluszys-code/sunnify-spotify-downloader)",
            forHTTPHeaderField: "User-Agent"
        )
        request.timeoutInterval = 20

        var data = Data()
        var response: URLResponse?
        for attempt in 0..<3 {
            await MusicBrainzRequestGate.shared.waitForSlot()
            (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
            if (http.statusCode == 503 || http.statusCode == 429), attempt < 2 {
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0) }
                let backoff = retryAfter ?? (attempt == 0 ? 2.0 : 4.0)
                try await Task.sleep(for: .seconds(min(max(backoff, 1), 30)))
                continue
            }
            guard (200..<300).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8) ?? ""
                if http.statusCode == 503 {
                    throw APIError.http(503, "MusicBrainz jest chwilowo niedostępny. Spróbuj ponownie za chwilę.")
                }
                throw APIError.http(http.statusCode, body)
            }
            break
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["releases"] as? [[String: Any]] else { throw APIError.badResponse }
        return rows.compactMap { row in
            guard let id = row["id"] as? String, let title = row["title"] as? String else { return nil }
            let credits = row["artist-credit"] as? [[String: Any]] ?? []
            let artists = credits.compactMap { item -> String? in
                if let name = item["name"] as? String { return name }
                return (item["artist"] as? [String: Any])?["name"] as? String
            }
            let artist = artists.joined(separator: ", ")
            return MusicBrainzRelease(
                id: id, title: title,
                artist: artist.isEmpty ? "Nieznany wykonawca" : artist,
                barcode: row["barcode"] as? String, date: row["date"] as? String,
                country: row["country"] as? String, status: row["status"] as? String,
                trackCount: row["track-count"] as? Int
            )
        }
    }
}

@MainActor
struct SunnifyAPI {
    let settings: AppSettings

    func searchDiscogs(barcode: String) async throws -> [DiscogsSearchRelease] {
        guard var components = URLComponents(string: settings.serverBaseURL) else {
            throw APIError.missingConfiguration
        }
        components.path = "/api/search-discogs"
        components.queryItems = [URLQueryItem(name: "barcode", value: barcode)]
        guard let url = components.url else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !settings.apiToken.isEmpty {
            request.setValue("Bearer \(settings.apiToken)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(DiscogsSearchResponse.self, from: data).results
    }

    func enqueue(spotifyURL: URL) async throws -> CreateJobResponse {
        guard let base = URL(string: settings.serverBaseURL),
              let url = URL(string: "/api/download", relativeTo: base) else {
            throw APIError.missingConfiguration
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !settings.apiToken.isEmpty {
            request.setValue("Bearer \(settings.apiToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(CreateJobRequest(url: spotifyURL.absoluteString))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(CreateJobResponse.self, from: data)
    }

    func enqueue(releaseMBID: String) async throws -> CreateJobResponse {
        guard let base = URL(string: settings.serverBaseURL),
              let url = URL(string: "/api/download-release", relativeTo: base) else {
            throw APIError.missingConfiguration
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !settings.apiToken.isEmpty {
            request.setValue("Bearer \(settings.apiToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(CreateReleaseJobRequest(releaseMBID: releaseMBID))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(CreateJobResponse.self, from: data)
    }

    func enqueue(discogsReleaseID: String) async throws -> CreateJobResponse {
        guard let base = URL(string: settings.serverBaseURL),
              let url = URL(string: "/api/download-discogs-release", relativeTo: base) else {
            throw APIError.missingConfiguration
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !settings.apiToken.isEmpty {
            request.setValue("Bearer \(settings.apiToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(
            CreateDiscogsReleaseJobRequest(discogsReleaseID: discogsReleaseID)
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(CreateJobResponse.self, from: data)
    }

    func fetchState() async throws -> BackendStateResponse {
        guard let base = URL(string: settings.serverBaseURL),
              let url = URL(string: "/api/state", relativeTo: base) else {
            throw APIError.missingConfiguration
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !settings.apiToken.isEmpty {
            request.setValue("Bearer \\(settings.apiToken)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(BackendStateResponse.self, from: data)
    }
}

@MainActor
final class AppSettings: ObservableObject {
    @Published var serverBaseURL: String {
        didSet { UserDefaults.standard.set(serverBaseURL, forKey: "serverBaseURL") }
    }
    @Published var apiToken: String {
        didSet { KeychainStore.save(apiToken, key: "sunnify-api-token") }
    }

    init() {
        serverBaseURL = UserDefaults.standard.string(forKey: "serverBaseURL") ?? "http://YOUR-TAILSCALE-HOSTNAME:8080"
        apiToken = KeychainStore.read(key: "sunnify-api-token") ?? ""
    }
}

enum KeychainStore {
    static func save(_ value: String, key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
        var insert = query
        insert[kSecValueData as String] = data
        SecItemAdd(insert as CFDictionary, nil)
    }

    static func read(key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key, kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
