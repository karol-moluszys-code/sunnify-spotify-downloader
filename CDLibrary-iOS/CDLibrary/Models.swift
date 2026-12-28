import Foundation

enum ReleaseSource: String, Codable, Hashable {
    case musicBrainz
    case discogs
}

struct MusicBrainzRelease: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let barcode: String?
    let date: String?
    let country: String?
    let status: String?
    let trackCount: Int?
    var source: ReleaseSource = .musicBrainz
    var format: String? = nil
    var label: String? = nil
}

struct DiscogsSearchResponse: Decodable { let results: [DiscogsSearchRelease] }

struct DiscogsSearchRelease: Decodable {
    let id: String
    let title: String
    let artist: String
    let date: String?
    let country: String?
    let barcode: String?
    let trackCount: Int?
    let format: String?
    let label: String?

    enum CodingKeys: String, CodingKey {
        case id, title, artist, date, country, barcode, format, label
        case trackCount = "track_count"
    }

    var catalogRelease: MusicBrainzRelease {
        MusicBrainzRelease(id: id, title: title, artist: artist, barcode: barcode,
            date: date, country: country, status: nil, trackCount: trackCount,
            source: .discogs, format: format, label: label)
    }
}

struct QueuedSpotifyLink: Identifiable, Hashable {
    let id: UUID
    let url: URL
    init(url: URL) { self.id = UUID(); self.url = url }
}

struct CreateJobRequest: Encodable { let url: String }

struct CreateReleaseJobRequest: Encodable {
    let releaseMBID: String
    enum CodingKeys: String, CodingKey { case releaseMBID = "release_mbid" }
}

struct CreateDiscogsReleaseJobRequest: Encodable {
    let discogsReleaseID: String
    enum CodingKeys: String, CodingKey { case discogsReleaseID = "discogs_release_id" }
}

struct CreateJobResponse: Decodable {
    let ok: Bool?
    let id: String
}

struct BackendStateResponse: Decodable {
    let current: DownloadJobState?
    let history: [DownloadJobState]
    let queued: Int
}

struct DownloadJobState: Decodable, Identifiable {
    let id: String
    let kind: String?
    let status: String
    let message: String?
    let landed: Int?
    let skipped: Int?
    let failed: Int?
    let started: Double?
    let finished: Double?
}
