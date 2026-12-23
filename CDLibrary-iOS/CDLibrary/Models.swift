import Foundation

struct MusicBrainzRelease: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let barcode: String?
    let date: String?
    let country: String?
    let status: String?
    let trackCount: Int?
}

struct QueuedSpotifyLink: Identifiable, Hashable {
    let id: UUID
    let url: URL

    init(url: URL) {
        self.id = UUID()
        self.url = url
    }
}

struct CreateJobRequest: Encodable {
    let url: String
}

struct CreateReleaseJobRequest: Encodable {
    let releaseMBID: String

    enum CodingKeys: String, CodingKey {
        case releaseMBID = "release_mbid"
    }
}

struct CreateJobResponse: Decodable {
    let ok: Bool?
    let id: String
}
