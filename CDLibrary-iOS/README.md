# CD Library — starter iOS + Share Extension (iOS 17+)

Natywny starter SwiftUI do skanowania kodów EAN płyt CD, wyszukiwania wydań w MusicBrainz i Discogs oraz przekazywania identyfikatora wybranego wydania do backendu Sunnify.

## Flow

1. Zeskanuj kod EAN płyty albo wpisz go ręcznie.
2. Aplikacja wyszukuje wydania w MusicBrainz oraz Discogs (Discogs przez backend).
3. Wybierz właściwe wydanie i dodaj je do kolejki.
4. Backend kieruje wydanie do odpowiedniej komendy CLI MusicBrainz lub Discogs.
5. Opcjonalnie można nadal dodać link Spotify przez Share Extension; ta ścieżka używa istniejącego `POST /api/download`.

Nie używamy Spotify Web API ani Spotify Client ID/Secret. Dane wydań pochodzą z MusicBrainz lub Discogs, a pobieranie realizuje Sunnify CLI na serwerze.

## Konfiguracja w Xcode

### App target

1. Utwórz projekt iOS App (SwiftUI), minimum iOS 17.
2. Dodaj wszystkie pliki z katalogu `CDLibrary` do targetu aplikacji.
3. Dodaj `NSCameraUsageDescription` z `CDLibrary/Info.plist.fragment`.
4. W Signing & Capabilities dodaj App Groups i utwórz grupę, np. `group.com.twojaccount.CDLibrary`.
5. Zmień `SharedLinkInbox.appGroup` w `CDLibrary/Services.swift` na identyfikator tej grupy.
6. Ustaw `CDLibrary/App.entitlements` jako plik entitlements targetu aplikacji i użyj tego samego identyfikatora grupy.

### Share Extension target (opcjonalny)

1. W Xcode wybierz File → New → Target → Share Extension.
2. Nazwij target np. `CDLibraryShareExtension`.
3. Dodaj `SpotifyShareExtension/ShareViewController.swift` do targetu rozszerzenia.
4. Skonfiguruj `NSExtension` zgodnie z `SpotifyShareExtension/Info.plist.fragment`.
5. Włącz App Groups również dla Share Extension i wybierz tę samą grupę.
6. Ustaw `SpotifyShareExtension/ShareExtension.entitlements` jako plik entitlements rozszerzenia.

Rozszerzenie zapisuje udostępniony link w App Group; główna aplikacja odczytuje go po uruchomieniu lub powrocie na pierwszy plan.

## Backend

Przykładowy backend dla tej aplikacji znajduje się w repozytorium w `examples/cd-library-docker-backend/`. Nie należy mylić go z istniejącym `web-app/sunnify-backend/`, który jest osobną aplikacją webową.

Aplikacja wysyła:
- `POST /api/download-release` z JSON `{"release_mbid":"..."}`.
- Opcjonalnie `POST /api/download` z JSON `{"url":"https://open.spotify.com/album/..."}`.

Wspólne endpointy:
- `GET /api/state`
- `GET /api/health`

W ustawieniach aplikacji podaj adres serwera osiągalny przez Tailscale. Nie wystawiaj backendu publicznie bez dodania uwierzytelniania i HTTPS. Obecny przykład wysyła Bearer token, jeśli go skonfigurujesz, ale backend musi go jawnie weryfikować, aby token rzeczywiście chronił endpointy.

Backend uruchamia `sunnify download-release`; używana instalacja CLI musi zawierać tę komendę i obsługiwać przekazywane jej opcje.

## Ograniczenia MVP

- To starter źródłowy, nie gotowy projekt `.xcodeproj`; targety i capabilities trzeba skonfigurować w Xcode.
- Kolejka po stronie iOS jest przechowywana w pamięci aplikacji.
- Status zadań nie jest jeszcze odświeżany automatycznie w aplikacji.
- Krótkie linki `spotify.link` nie są rozwijane przez Share Extension.

## Discogs fallback

Backend udostępnia `GET /api/search-discogs?barcode=<EAN>` oraz
`POST /api/download-discogs-release` z polem `discogs_release_id`.
Ustaw `DISCOGS_TOKEN` w środowisku backendu. Token nie trafia do aplikacji iOS.
