import AVFoundation
import UIKit
import Combine

class CameraController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    private var photoOutput = AVCapturePhotoOutput()
    private var movieOutput = AVCaptureMovieFileOutput()
    private var videoDevice: AVCaptureDevice?

    @Published var isRecording = false
    @Published var flashMode: AVCaptureDevice.FlashMode = .auto
    @Published var isFrontCamera = false
    @Published var zoomFactor: CGFloat = 1.0

    var onPhotoCaptured: ((Data) -> Void)?
    var onVideoSaved: ((URL) -> Void)?
    var onError: ((String) -> Void)?

    private var videoTempURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("vmi_temp_\(UUID().uuidString).mp4")
    }

    override init() {
        super.init()
        setupSession()
    }

    private func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .high

        addVideoInput(front: false)

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }

        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        }

        session.commitConfiguration()
    }

    @discardableResult
    private func addVideoInput(front: Bool) -> Bool {
        // Remove existing video inputs
        session.inputs
            .compactMap { $0 as? AVCaptureDeviceInput }
            .filter { $0.device.hasMediaType(.video) }
            .forEach { session.removeInput($0) }

        let position: AVCaptureDevice.Position = front ? .front : .back
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return false }

        session.addInput(input)
        videoDevice = device
        return true
    }

    func start() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    func stop() {
        session.stopRunning()
    }

    // MARK: - Photo

    func capturePhoto() {
        let settings = AVCapturePhotoSettings()
        settings.flashMode = flashMode
        settings.photoQualityPrioritization = .speed
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    // MARK: - Video

    func startRecording() {
        guard !movieOutput.isRecording else { return }
        let url = videoTempURL
        movieOutput.startRecording(to: url, recordingDelegate: self)
        DispatchQueue.main.async { self.isRecording = true }
    }

    func stopRecording() {
        guard movieOutput.isRecording else { return }
        movieOutput.stopRecording()
        DispatchQueue.main.async { self.isRecording = false }
    }

    // MARK: - Controls

    func toggleCamera() {
        session.beginConfiguration()
        isFrontCamera.toggle()
        addVideoInput(front: isFrontCamera)
        session.commitConfiguration()
    }

    func cycleFlash() {
        switch flashMode {
        case .auto: flashMode = .on
        case .on:   flashMode = .off
        case .off:  flashMode = .auto
        @unknown default: flashMode = .auto
        }
    }

    func setZoom(_ factor: CGFloat) {
        guard let device = videoDevice else { return }
        let clamped = max(1.0, min(factor, device.activeFormat.videoMaxZoomFactor))
        try? device.lockForConfiguration()
        device.videoZoomFactor = clamped
        device.unlockForConfiguration()
        zoomFactor = clamped
    }

    func focus(at devicePoint: CGPoint) {
        guard let device = videoDevice else { return }

        do {
            try device.lockForConfiguration()

            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = devicePoint
                if device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                } else if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            }

            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = devicePoint
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                } else if device.isExposureModeSupported(.autoExpose) {
                    device.exposureMode = .autoExpose
                }
            }

            device.isSubjectAreaChangeMonitoringEnabled = true
            device.unlockForConfiguration()
        } catch {
            onError?("Failed to focus")
        }
    }
}

// MARK: - Photo Delegate

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            onError?(error.localizedDescription)
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            onError?("Failed to get photo data")
            return
        }
        onPhotoCaptured?(data)
    }
}

// MARK: - Video Delegate

extension CameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        if let error = error {
            onError?(error.localizedDescription)
            return
        }
        onVideoSaved?(outputFileURL)
    }
}
