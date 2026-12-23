import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let appGroup = "group.com.example.CDLibrary"
    private let storageKey = "pendingSpotifyURLs"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let label = UILabel()
        label.text = "Dodawanie linku Spotify do CD Library…"
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        receiveSharedURL { [weak self] url in
            guard let self else { return }
            DispatchQueue.main.async {
                if let url, self.isSpotifyURL(url),
                   let defaults = UserDefaults(suiteName: self.appGroup) {
                    var pending = defaults.stringArray(forKey: self.storageKey) ?? []
                    pending.append(url.absoluteString)
                    defaults.set(pending, forKey: self.storageKey)
                    label.text = "Link zapisany. Wróć do CD Library."
                } else {
                    label.text = "Nie znaleziono prawidłowego linku Spotify."
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    self.extensionContext?.completeRequest(returningItems: nil)
                }
            }
        }
    }

    private func receiveSharedURL(completion: @escaping (URL?) -> Void) {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty else { completion(nil); return }
        let supported = [UTType.url.identifier, UTType.plainText.identifier]
        guard let provider = providers.first(where: { supported.contains(where: { provider.hasItemConformingToTypeIdentifier($0) }) }) else {
            completion(nil); return
        }
        let type = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
            ? UTType.url.identifier : UTType.plainText.identifier
        provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
            let text: String?
            if let url = item as? URL { text = url.absoluteString }
            else if let value = item as? String { text = value }
            else if let value = item as? NSURL { text = value.absoluteString }
            else { text = nil }
            let url = text.flatMap { Self.extractSpotifyURL(from: $0) }
            completion(url)
        }
    }

    private static func extractSpotifyURL(from text: String) -> URL? {
        let pattern = #"https?://(?:open\.)?spotify\.com/(?:album|track|playlist)/[A-Za-z0-9]+(?:\?[^\s]*)?"#
        guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
        return URL(string: String(text[range]))
    }

    private func isSpotifyURL(_ url: URL) -> Bool {
        guard url.scheme == "https", ["open.spotify.com", "spotify.com"].contains(url.host ?? "") else { return false }
        return ["album", "track", "playlist"].contains(url.pathComponents.dropFirst().first ?? "")
    }
}
