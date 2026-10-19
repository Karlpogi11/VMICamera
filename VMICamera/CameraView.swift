import SwiftUI
import AVFoundation
import Combine

struct CameraView: View {
    @EnvironmentObject var session: VMISession
    @StateObject private var camera = CameraController()
    @AppStorage("camera.grid.enabled") private var isGridEnabled = false
    @AppStorage(CapturePreferenceKeys.imageSize) private var captureImageSizeRaw = CaptureImageSizeOption.below500kb.rawValue

    @State private var captureMode: CaptureMode = .photo
    @State private var showFiles = false
    @State private var showCaptureSettings = false
    @State private var flashFeedback = false
    @State private var isShutterPressed = false
    @State private var lastThumb: UIImage? = nil
    @State private var lastCapturedFileName = ""
    @State private var pinchZoom: CGFloat = 1.0
    @State private var focusPoint: CGPoint? = nil
    @State private var recordingError: String? = nil
    @State private var recordingStartedAt: Date? = nil
    @State private var storageErrorCancellables = Set<AnyCancellable>()

    enum CaptureMode { case photo, video }

    var body: some View {
        GeometryReader { geometry in
            let topInset = geometry.safeAreaInsets.top
            let bottomInset = geometry.safeAreaInsets.bottom

            ZStack {
                Color.black.ignoresSafeArea()

                // Live preview
                ZStack {
                    CameraPreview(session: camera.session) { devicePoint, layerPoint in
                        camera.focus(at: devicePoint)
                        showFocus(at: layerPoint)
                    }

                    if isGridEnabled {
                        CameraGridOverlay()
                            .transition(.opacity)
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
                    Color.black.opacity(0.08)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: 0)
                    bottomControls
                }
                .padding(.top, topInset + 8)
                .padding(.bottom, max(12, bottomInset + 4))
            }
        }
        .onAppear {
            isShutterPressed = false
            camera.start()
            lastCapturedFileName = session.capturedFiles.last?.displayName ?? ""
            camera.onPhotoCaptured = { data in
                let imageSizeOption = selectedImageSizeOption
                updateThumb(data: data)
                session.savePhotoFile(data: data, imageSizeOption: imageSizeOption) { localURL in
                    guard let localURL else { return }
                    lastCapturedFileName = localURL.deletingPathExtension().lastPathComponent
                }
            }
            camera.onVideoSaved = { tempURL in
                if let localURL = session.saveVideoFile(from: tempURL, ext: "mp4") {
                    DispatchQueue.main.async {
                        lastCapturedFileName = localURL.deletingPathExtension().lastPathComponent
                    }
                }
            }
            camera.onError = { message in
                DispatchQueue.main.async {
                    recordingError = message
                }
            }
            session.$lastStorageError
                .compactMap { $0 }
                .sink { message in
                    recordingError = message
                    session.lastStorageError = nil
                }
                .store(in: &storageErrorCancellables)
        }
        .onDisappear {
            camera.stop()
            storageErrorCancellables.removeAll()
        }
        .onChange(of: camera.isRecording) { _, isRecording in
            recordingStartedAt = isRecording ? Date() : nil
        }
        .alert("Camera", isPresented: Binding(
            get: { recordingError != nil },
            set: { if !$0 { recordingError = nil } }
        )) {
            Button("OK", role: .cancel) { recordingError = nil }
        } message: {
            Text(recordingError ?? "")
        }
        .sheet(isPresented: $showFiles) { FilesView().environmentObject(session) }
        .sheet(isPresented: $showCaptureSettings) { CaptureSettingsView() }
        .statusBarHidden(true)
    }

    // MARK: - Top Bar

    var topBar: some View {
        HStack(spacing: 10) {
            // Finish session (disabled while recording so the file can finalize)
            Button(action: { session.finishSession() }) {
                Label("Finish", systemImage: "checkmark.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(.ultraThinMaterial.opacity(0.8))
                    .clipShape(Capsule())
                    .opacity(camera.isRecording || camera.isFinishingRecording ? 0.4 : 1.0)
            }
            .disabled(camera.isRecording || camera.isFinishingRecording)

            // Session info pill
            VStack(spacing: 1) {
                Text(session.activeCaptureBaseName)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(session.mainFolder) / \(session.activeSubfolder)")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial.opacity(0.8))
            .clipShape(Capsule())

            HStack(spacing: 10) {
                // Capture settings
                Button(action: { showCaptureSettings = true }) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial.opacity(0.8))
                        .clipShape(Circle())
                }

                // Grid
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isGridEnabled.toggle()
                    }
                }) {
                    Image(systemName: "square.grid.3x3")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(isGridEnabled ? .white : .white.opacity(0.7))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial.opacity(0.8))
                        .clipShape(Circle())
                }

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
        }
        .padding(.horizontal, 16)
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
            // Recording indicator (also blocks mode switch from hiding the stop button)
            if camera.isRecording || camera.isFinishingRecording {
                recordingIndicator
            }

            // Mode picker — locked while recording so the stop button can't disappear
            Picker("Mode", selection: $captureMode) {
                Text("Photo").tag(CaptureMode.photo)
                Text("Video").tag(CaptureMode.video)
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
            .disabled(camera.isRecording || camera.isFinishingRecording)
            .opacity(camera.isRecording || camera.isFinishingRecording ? 0.4 : 1.0)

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

                // Flip camera — blocked while recording (reconfiguring mid-record breaks stop)
                Button(action: { camera.toggleCamera() }) {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                        .frame(width: 52, height: 52)
                        .background(.ultraThinMaterial.opacity(0.6))
                        .clipShape(Circle())
                        .opacity(camera.isRecording || camera.isFinishingRecording ? 0.4 : 1.0)
                }
                .frame(maxWidth: .infinity)
                .disabled(camera.isRecording || camera.isFinishingRecording)
            }
            .padding(.horizontal, 24)

            if !lastCapturedFileName.isEmpty {
                Text("Last: \(lastCapturedFileName)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
            }

            // Next file label
            Text("Next: \(session.activeCaptureBaseName)_\(session.captureCounter)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white.opacity(0.5))
                .lineLimit(1)
                .truncationMode(.middle)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    var shutterButton: some View {
        if captureMode == .photo {
            Circle()
                .fill(.white)
                .frame(width: 72, height: 72)
                .overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 3).padding(-5))
                .scaleEffect((flashFeedback || isShutterPressed) ? 0.94 : 1.0)
                .animation(.easeOut(duration: 0.12), value: flashFeedback || isShutterPressed)
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            capturePhotoNow()
                        }
                        .onEnded { _ in
                            isShutterPressed = false
                        }
                )
                .accessibilityLabel("Capture photo")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Captures a photo immediately")
        } else {
            Button(action: {
                if camera.isRecording { camera.stopRecording() }
                else if !camera.isFinishingRecording { camera.startRecording() }
            }) {
                ZStack {
                    Circle()
                        .fill(camera.isRecording ? Color.red : Color.white)
                        .frame(width: 72, height: 72)
                        .overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 3).padding(-5))

                    if camera.isFinishingRecording {
                        ProgressView()
                            .tint(.white)
                    } else if camera.isRecording {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(.white)
                            .frame(width: 24, height: 24)
                    }
                }
            }
            .disabled(!camera.isSessionReady || camera.isFinishingRecording)
            .frame(width: 84, height: 84)
            .contentShape(Rectangle())
            .accessibilityLabel(camera.isRecording ? "Stop recording" : "Start recording")
        }
    }

    @ViewBuilder
    var recordingIndicator: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(camera.isFinishingRecording ? Color.orange : Color.red)
                .frame(width: 8, height: 8)
            if camera.isFinishingRecording {
                Text("Stopping…")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
            } else if let startedAt = recordingStartedAt {
                TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
                    Text("REC \(formattedDuration(from: startedAt, to: context.date))")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                }
            } else {
                Text("REC")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.55))
        .clipShape(Capsule())
    }

    func formattedDuration(from start: Date, to end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSince(start)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - Helpers

    private func capturePhotoNow() {
        guard !isShutterPressed else { return }
        isShutterPressed = true
        triggerFlash()
        camera.capturePhoto()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            isShutterPressed = false
        }
    }

    func triggerFlash() {
        withAnimation(.easeIn(duration: 0.05)) { flashFeedback = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeOut(duration: 0.15)) { flashFeedback = false }
        }
    }

    func updateThumb(data: Data) {
        DispatchQueue.global(qos: .userInitiated).async {
            let thumbnail = UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 160, height: 160))
            DispatchQueue.main.async {
                lastThumb = thumbnail
            }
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

    private var selectedImageSizeOption: CaptureImageSizeOption {
        CaptureImageSizeOption(rawValue: captureImageSizeRaw) ?? .below500kb
    }
}

private struct CameraGridOverlay: View {
    private let lineColor = Color.white.opacity(0.22)
    private let lineWidth: CGFloat = 0.8

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let verticals = [size.width / 3.0, (size.width * 2.0) / 3.0]
            let horizontals = [size.height / 3.0, (size.height * 2.0) / 3.0]

            Path { path in
                for x in verticals {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                }

                for y in horizontals {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
            }
            .stroke(lineColor, lineWidth: lineWidth)
        }
        .allowsHitTesting(false)
    }
}
