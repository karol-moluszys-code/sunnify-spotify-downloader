import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: ScanQueueStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingScanner = false
    @State private var showingSettings = false
    @State private var manualBarcode = ""
    @FocusState private var barcodeFieldFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showingScanner = true } label: {
                        Label("Skanuj kod kreskowy CD", systemImage: "barcode.viewfinder").font(.headline)
                    }.disabled(store.isLoading)
                    HStack {
                        TextField("Wpisz EAN ręcznie", text: $manualBarcode)
                            .keyboardType(.numberPad)
                            .focused($barcodeFieldFocused)
                        Button("Szukaj") {
                            barcodeFieldFocused = false
                            Task { await store.scan(barcode: manualBarcode) }
                        }
                            .disabled(manualBarcode.isEmpty || store.isLoading)
                    }
                }

                if let barcode = store.lastBarcode {
                    Section("Ostatni kod") { Text(barcode).monospacedDigit() }
                }

                if !store.releases.isEmpty {
                    Section("Wybierz wydanie") {
                        ForEach(store.releases) { release in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text(release.title).font(.headline)
                                    Spacer()
                                    Text(release.source == .discogs ? "Discogs" : "MusicBrainz")
                                        .font(.caption2).padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(.secondary.opacity(0.12), in: Capsule())
                                }
                                Text(release.artist).font(.subheadline).foregroundStyle(.secondary)
                                Text([release.date, release.country, release.format, release.label].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Text("\(release.trackCount ?? 0) utworów")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    Button { store.addReleaseToQueue(release) } label: {
                                        Label("Dodaj do kolejki", systemImage: "plus.circle")
                                    }
                                    .font(.subheadline)
                                    .disabled(store.selectedReleases.contains(where: { $0.id == release.id }))
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                }

                if !store.selectedReleases.isEmpty {
                    Section("Kolejka CD · \(store.selectedReleases.count)") {
                        ForEach(store.selectedReleases) { release in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(release.title).font(.headline)
                                    Text(release.artist).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) { store.removeReleaseFromQueue(release) } label: {
                                    Image(systemName: "minus.circle")
                                }.buttonStyle(.plain)
                            }
                        }
                        Button { Task { await store.submitReleaseBatch() } } label: {
                            Label("Wyślij wydania do Sunnify", systemImage: "arrow.down.circle.fill")
                        }.disabled(store.isLoading)
                    }
                }

                Section {
                    Label("Możesz też dodać album przez Udostępnij w Spotify — ta ścieżka pozostaje opcjonalna.", systemImage: "square.and.arrow.up")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button { store.consumeSharedLinks() } label: {
                        Label("Sprawdź odebrane linki", systemImage: "arrow.clockwise")
                    }
                } header: { Text("Dodawanie albumu") }

                if !store.selectedLinks.isEmpty {
                    Section("Kolejka do pobrania · \(store.selectedLinks.count)") {
                        ForEach(store.selectedLinks) { link in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Link Spotify").font(.headline)
                                    Text(link.url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                                Spacer()
                                Button(role: .destructive) { store.removeFromBatch(link) } label: {
                                    Image(systemName: "minus.circle")
                                }.buttonStyle(.plain)
                            }
                        }
                        Button { Task { await store.submitBatch() } } label: {
                            Label("Wyślij do Sunnify", systemImage: "arrow.down.circle.fill")
                        }.disabled(store.isLoading)
                    }
                }

                if !store.submittedJobs.isEmpty {
                    Section("Pobieranie") {
                        ForEach(store.submittedJobs, id: \.self) { id in
                            let job = store.downloadJobs[id]
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(jobTitle(job?.kind))
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    jobStatusBadge(job?.status)
                                }
                                Text(job?.message ?? "Oczekiwanie na uruchomienie…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 12) {
                                    Label("\(job?.landed ?? 0) pobranych", systemImage: "checkmark.circle")
                                    if (job?.skipped ?? 0) > 0 {
                                        Label("\(job?.skipped ?? 0) pominiętych", systemImage: "forward")
                                    }
                                    if (job?.failed ?? 0) > 0 {
                                        Label("\(job?.failed ?? 0) błędów", systemImage: "exclamationmark.triangle")
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                if job?.status == "running" {
                                    ProgressView()
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        if store.queuedJobsCount > 0 {
                            Text("W kolejce backendu: \(store.queuedJobsCount)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let error = store.statusPollingError {
                            Text("Nie można odświeżyć statusu: \(error)")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                if let status = store.statusMessage { Section { Text(status).foregroundStyle(.secondary) } }
                if let error = store.errorMessage { Section { Text(error).foregroundStyle(.red) } }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("CD Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showingScanner) {
                NavigationStack {
                    BarcodeScannerView { code in
                        showingScanner = false
                        Task { await store.scan(barcode: code) }
                    }
                    .ignoresSafeArea()
                    .navigationTitle("Skanuj CD")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Zamknij") { showingScanner = false } } }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView(settings: store.settings) }
            .onAppear { store.consumeSharedLinks() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { store.consumeSharedLinks() }
            }
            .overlay {
                if store.isLoading {
                    ZStack {
                        Color.black.opacity(0.08).ignoresSafeArea()
                        ProgressView("Przetwarzanie…")
                            .padding(20)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
            }
        }
    }
    
    @ViewBuilder
    private func jobStatusBadge(_ status: String?) -> some View {
        switch status {
        case "running":
            Label("Pobieranie", systemImage: "arrow.down.circle")
                .font(.caption).foregroundStyle(.blue)
        case "done":
            Label("Zakończono", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(.green)
        case "error":
            Label("Błąd", systemImage: "exclamationmark.circle.fill")
                .font(.caption).foregroundStyle(.red)
        default:
            Label("Oczekuje", systemImage: "clock")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func jobTitle(_ kind: String?) -> String {
        switch kind {
        case "discogs_release": return "Wydanie Discogs"
        case "musicbrainz_release": return "Wydanie MusicBrainz"
        case "spotify": return "Link Spotify"
        default: return "Zadanie Sunnify"
        }
    }
}
