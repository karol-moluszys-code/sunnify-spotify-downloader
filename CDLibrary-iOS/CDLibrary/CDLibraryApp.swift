import SwiftUI

@main
struct CDLibraryApp: App {
    @StateObject private var library = ScanQueueStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
        }
    }
}
