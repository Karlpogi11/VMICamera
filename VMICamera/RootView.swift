import SwiftUI

struct RootView: View {
    @StateObject private var session = VMISession()
    @State private var showSetup = false

    var body: some View {
        Group {
            if session.isSessionActive {
                CameraView()
                    .environmentObject(session)
            } else {
                LibraryHomeView(showSetup: $showSetup)
                    .environmentObject(session)
                    .sheet(isPresented: $showSetup) {
                        SetupView()
                            .environmentObject(session)
                    }
                    .onChange(of: session.isSessionActive) { _, isActive in
                        if !isActive {
                            session.refreshLibrary()
                        }
                    }
            }
        }
        .onAppear {
            ShareSheet.prewarmIfNeeded()
        }
    }
}
