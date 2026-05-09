import SwiftUI
import AVFoundation

struct CameraView: View {
    @EnvironmentObject var session: VMISession
    @StateObject private var camera = CameraController()

    @State private var captureMode: CaptureMode = .photo
    @State private var showFiles = false
    @State private var flashFeedback = false
    @State private var lastThumb: UIImage? = nil
    @State private var lastCapturedFileName = ""
    @State private var showEndConfirm = false
    @State private var pinchZoom: CGFloat = 1.0
    @State private var focusPoint: CGPoint? = nil

    enum CaptureMode { case photo, video }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Live preview
            ZStack {
                CameraPreview(session: camera.session) { devicePoint, layerPoint in
                    camera.focus(at: devicePoint)
                    showFocus(at: layerPoint)
                }

                if let focusPoint {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.yellow.opacity(0.9), lineWidth: 2)
                        .frame(width: 72, height: 72)
                        .position(focusPoint)
                        .transition(.opacity)
                }
            }
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .gesture(
                MagnificationGesture()
                    .onChanged { val in
                        camera.setZoom(pinchZoom * val)
                    }
                    .onEnded { val in
                        pinchZoom = min(max(pinchZoom * val, 1.0), 5.0)
                    }
            )

            // Flash feedback overlay
            if flashFeedback {
                Color.white.ignoresSafeArea()
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                topBar
                Spacer()
                bottomControls
            }
        }
        .onAppear {
            camera.start()
            PhotoLibrarySaver.shared.prepareAlbum(named: session.photoAlbumName)
            lastCapturedFileName = session.capturedFiles.last?.displayName ?? ""
            camera.onPhotoCaptured = { data in
                guard let localURL = session.saveFile(data: data, ext: "jpg") else { return }
                PhotoLibrarySaver.shared.savePhoto(fileURL: localURL, albumName: session.photoAlbumName)
                updateThumb(data: data)
                DispatchQueue.main.async {
                    lastCapturedFileName = localURL.deletingPathExtension().lastPathComponent
                }
                triggerFlash()
            }
            camera.onVideoSaved = { tempURL in
                if let localURL = session.saveVideoFile(from: tempURL, ext: "mp4") {
                    PhotoLibrarySaver.shared.saveVideo(fileURL: localURL, albumName: session.photoAlbumName)
                    DispatchQueue.main.async {
                        lastCapturedFileName = localURL.deletingPathExtension().lastPathComponent
                    }
                }
            }
        }
        .onDisappear { camera.stop() }
        .sheet(isPresented: $showFiles) { FilesView().environmentObject(session) }
        .confirmationDialog("Finish Session?", isPresented: $showEndConfirm, titleVisibility: .visible) {
            Button("Finish & Return to Folders", role: .destructive) { session.resetSession() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(session.capturedFiles.count) file(s) saved to \(session.mainFolder)/\(session.activeSubfolder)")
        }
        .statusBarHidden(true)
    }

    // MARK: - Top Bar

    var topBar: some View {
        HStack(spacing: 16) {
            // Finish session
            Button(action: { showEndConfirm = true }) {
                Label("Finish", systemImage: "checkmark.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(.ultraThinMaterial.opacity(0.8))
                    .clipShape(Capsule())
            }

            Spacer()

            // Session info pill
            VStack(spacing: 1) {
                Text(session.activeCaptureBaseName)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
                Text("\(session.mainFolder) / \(session.activeSubfolder)")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.7))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial.opacity(0.8))
            .clipShape(Capsule())

            Spacer()

            // Flash
            Button(action: { camera.cycleFlash() }) {
                Image(systemName: flashIcon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(camera.flashMode == .on ? .yellow : .white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial.opacity(0.8))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 60)
    }

    var flashIcon: String {
        switch camera.flashMode {
        case .auto: return "bolt.badge.a"
        case .on:   return "bolt.fill"
        case .off:  return "bolt.slash"
        @unknown default: return "bolt.badge.a"
        }
    }

    // MARK: - Bottom Controls

    var bottomControls: some View {
        VStack(spacing: 16) {
            // Mode picker
            Picker("Mode", selection: $captureMode) {
                Text("Photo").tag(CaptureMode.photo)
                Text("Video").tag(CaptureMode.video)
            }
            .pickerStyle(.segmented)
            .frame(width: 180)

            // Main row: thumb | shutter | flip
            HStack(spacing: 0) {
                // Thumbnail / files count
                Button(action: { showFiles = true }) {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let thumb = lastThumb {
                                Image(uiImage: thumb)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color.white.opacity(0.15)
                            }
                        }
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(.white.opacity(0.3), lineWidth: 1)
                        )

                        if !session.capturedFiles.isEmpty {
                            Text("\(session.capturedFiles.count)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.black)
                                .padding(3)
                                .background(Color.white)
                                .clipShape(Circle())
                                .offset(x: 6, y: 6)
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                // Shutter
                shutterButton
                    .frame(maxWidth: .infinity)

                // Flip camera
                Button(action: { camera.toggleCamera() }) {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                        .frame(width: 52, height: 52)
                        .background(.ultraThinMaterial.opacity(0.6))
                        .clipShape(Circle())
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)

            if !lastCapturedFileName.isEmpty {
                Text("Last: \(lastCapturedFileName)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
            }

            // Next file label
            Text("Next: \(session.activeCaptureBaseName)_\(session.captureCounter)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white.opacity(0.5))
                .padding(.bottom, 40)
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder
    var shutterButton: some View {
        if captureMode == .photo {
            Button(action: { camera.capturePhoto() }) {
                Circle()
                    .fill(.white)
                    .frame(width: 72, height: 72)
                    .overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 3).padding(-5))
            }
        } else {
            Button(action: {
                if camera.isRecording { camera.stopRecording() }
                else { camera.startRecording() }
            }) {
                ZStack {
                    Circle()
                        .fill(camera.isRecording ? Color.red : Color.white)
                        .frame(width: 72, height: 72)
                        .overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 3).padding(-5))

                    if camera.isRecording {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(.white)
                            .frame(width: 24, height: 24)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    func triggerFlash() {
        withAnimation(.easeIn(duration: 0.05)) { flashFeedback = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeOut(duration: 0.15)) { flashFeedback = false }
        }
    }

    func updateThumb(data: Data) {
        if let img = UIImage(data: data) {
            DispatchQueue.main.async { lastThumb = img }
        }
    }

    func showFocus(at point: CGPoint) {
        withAnimation(.easeInOut(duration: 0.12)) {
            focusPoint = point
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            withAnimation(.easeOut(duration: 0.2)) {
                focusPoint = nil
            }
        }
    }
}
