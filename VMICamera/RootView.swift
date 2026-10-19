import SwiftUI

struct RootView: View {
    @StateObject private var session = VMISession()
    @State private var showSetup = false
    @State private var pendingMainFolderToOpen: String?

    var body: some View {
        Group {
            if session.isSessionActive {
                CameraView()
                .environmentObject(session)
            } else {
                LibraryHomeView(
                    showSetup: $showSetup,
                    pendingMainFolderToOpen: $pendingMainFolderToOpen
                )
                .environmentObject(session)
                .sheet(isPresented: $showSetup) {
                    SetupView()
                        .environmentObject(session)
                    }
            }
        }
        .onAppear {
            ShareSheet.prewarmIfNeeded()
            consumePendingMainFolderIfNeeded()
        }
        .onChange(of: session.postSessionMainFolder) { _, _ in
            consumePendingMainFolderIfNeeded()
        }
    }

    private func consumePendingMainFolderIfNeeded() {
        if let folder = session.consumePostSessionMainFolder() {
            pendingMainFolderToOpen = folder
        }
    }
}
