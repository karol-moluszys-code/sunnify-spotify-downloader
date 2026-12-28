import Foundation
import SwiftUI
import Combine

@MainActor
final class ScanQueueStore: ObservableObject {
    @Published var releases: [MusicBrainzRelease] = []
    @Published var selectedRelease: MusicBrainzRelease?
    @Published var selectedReleases: [MusicBrainzRelease] = []
    @Published var selectedLinks: [QueuedSpotifyLink] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var lastBarcode: String?
    @Published var submittedJobs: [String] = []
    @Published var downloadJobs: [String: DownloadJobState] = [:]
    @Published var queuedJobsCount = 0
    @Published var statusPollingError: String?
    private var statusPollingTask: Task<Void, Never>?

    let settings = AppSettings()
    private let musicBrainz = MusicBrainzService()

    func scan(barcode: String) async {
        let normalized = String(barcode.filter { $0 >= "0" && $0 <= "9" })
        guard (8...14).contains(normalized.count) else {
            errorMessage = "Kod kreskowy powinien zawierać od 8 do 14 cyfr."
            return
        }
        lastBarcode = normalized
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }
        var found: [MusicBrainzRelease] = []
        var failures: [String] = []
        do {
            found.append(contentsOf: try await musicBrainz.search(barcode: normalized))
        } catch {
            failures.append("MusicBrainz: \(error.localizedDescription)")
        }
        do {
            let api = SunnifyAPI(settings: settings)
            found.append(contentsOf: try await api.searchDiscogs(barcode: normalized).map(\.catalogRelease))
        } catch {
            failures.append("Discogs: \(error.localizedDescription)")
        }
        releases = found
        if found.isEmpty {
            errorMessage = failures.isEmpty
                ? "Nie znaleziono wydania dla kodu \(normalized)."
                : failures.joined(separator: "\n")
        } else if !failures.isEmpty {
            statusMessage = "Część katalogów jest niedostępna: " + failures.joined(separator: " · ")
        }
    }

    func addReleaseToQueue(_ release: MusicBrainzRelease) {
        guard !selectedReleases.contains(where: { $0.id == release.id }) else { return }
        selectedReleases.append(release)
        statusMessage = "Dodano „\(release.title)” do kolejki."
    }

    func removeReleaseFromQueue(_ release: MusicBrainzRelease) {
        selectedReleases.removeAll { $0.id == release.id }
    }

    func submitReleaseBatch() async {
        guard !selectedReleases.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }
        let api = SunnifyAPI(settings: settings)
        var successfulIDs = Set<String>()
        for release in selectedReleases {
            do {
                let job: CreateJobResponse
                if release.source == .discogs {
                    job = try await api.enqueue(discogsReleaseID: release.id)
                } else {
                    job = try await api.enqueue(releaseMBID: release.id)
                }
                submittedJobs.append(job.id)
                successfulIDs.insert(release.id)
            } catch {
                errorMessage = "Nie udało się wysłać „\(release.title)”: \(error.localizedDescription)"
                break
            }
        }
        selectedReleases.removeAll { successfulIDs.contains($0.id) }
        if errorMessage == nil {
            statusMessage = "Wysłano \(successfulIDs.count) wydań do Sunnify."
        }
        startStatusPolling()
    }


    func refreshDownloadStatus() async {
        do {
            let state = try await SunnifyAPI(settings: settings).fetchState()
            queuedJobsCount = state.queued
            if let current = state.current {
                downloadJobs[current.id] = current
            }
            for job in state.history {
                downloadJobs[job.id] = job
            }
            statusPollingError = nil
        } catch {
            statusPollingError = error.localizedDescription
        }
    }

    private func startStatusPolling() {
        guard statusPollingTask == nil, !submittedJobs.isEmpty else { return }
        statusPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshDownloadStatus()
                let allFinished = self.submittedJobs.allSatisfy {
                    let status = self.downloadJobs[$0]?.status
                    return status == "done" || status == "error"
                }
                if allFinished {
                    self.statusPollingTask = nil
                    return
                }
                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    return
                }
            }
        }
    }

    func consumeSharedLinks() {
        guard let defaults = UserDefaults(suiteName: SharedLinkInbox.appGroup) else {
            errorMessage = "Brak App Group. Skonfiguruj tę samą grupę dla aplikacji i Share Extension."
            return
        }
        let values = defaults.stringArray(forKey: SharedLinkInbox.pendingURLsKey) ?? []
        guard !values.isEmpty else { return }
        defaults.removeObject(forKey: SharedLinkInbox.pendingURLsKey)
        for value in values {
            guard let url = URL(string: value), Self.isSpotifyURL(url),
                  !selectedLinks.contains(where: { $0.url == url }) else { continue }
            selectedLinks.append(QueuedSpotifyLink(url: url))
        }
        if !values.isEmpty { statusMessage = "Odebrano link Spotify z menu Udostępnij." }
    }

    private static func isSpotifyURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              ["open.spotify.com", "www.spotify.com"].contains(url.host?.lowercased() ?? "") else { return false }
        return ["album", "track", "playlist"].contains(url.pathComponents.dropFirst().first ?? "")
    }

    func removeFromBatch(_ link: QueuedSpotifyLink) {
        selectedLinks.removeAll { $0.id == link.id }
    }

    func submitBatch() async {
        guard !selectedLinks.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }
        let api = SunnifyAPI(settings: settings)
        var successfulIDs: [UUID] = []
        for link in selectedLinks {
            do {
                let job = try await api.enqueue(spotifyURL: link.url)
                submittedJobs.append(job.id)
                successfulIDs.append(link.id)
            } catch {
                errorMessage = "Nie udało się wysłać \(link.url.absoluteString): \(error.localizedDescription)"
                break
            }
        }
        selectedLinks.removeAll { successfulIDs.contains($0.id) }
        if errorMessage == nil { statusMessage = "Wysłano \(successfulIDs.count) zadań do Sunnify." }
        startStatusPolling()
    }
}
