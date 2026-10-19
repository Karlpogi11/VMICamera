import SwiftUI
import AVFoundation

struct QRScannerView: View {
    let onUse: (String) -> Void
    let onCancel: () -> Void
    @ObservedObject var scanner: QRScannerController

    @State private var previewLayer: AVCaptureVideoPreviewLayer?
    @State private var previewSize: CGSize = .zero
    @State private var reticle: CGRect = .zero

    var body: some View {
        GeometryReader { geo in
            let size = previewSize.width < 1 ? geo.size : previewSize
            let computed = Self.reticleRect(in: size)

            ZStack {

                QRScannerPreview(session: scanner.session) { layer in
                    previewLayer = layer
                    previewSize = layer.bounds.size
                }
                .ignoresSafeArea()

                scrim(around: computed, in: size)
                reticleBrackets(for: computed)

                VStack(spacing: 0) {
                    topBar
                        .padding(.top, 60)
                    Spacer(minLength: 0)
                    bottomPanel
                        .padding(.bottom, 34)
                }
                .padding(.horizontal, 20)
            }
            .onChange(of: computed) { _, newValue in
                reticle = newValue
            }
            .onChange(of: previewLayer) { _, _ in
                applyScanningRect()
            }
            .onChange(of: reticle) { _, _ in
                applyScanningRect()
            }
            // The controller is owned and started by SetupView
            // (pre-warmed so the camera is already focused when
            // the cover opens). The reticle is computed in the
            // preview layer's bounds space so rectOfInterest is
            // exact, which is what makes detection fast.
            .onChange(of: scanner.scannedValue) { _, value in
                if value != nil { scanner.stop() }
            }
        }
        .background(Color.black)
    }

    private func applyScanningRect() {
        guard let previewLayer, !reticle.isEmpty else { return }
        // reticle is in the preview layer's bounds space, so the
        // conversion to the metadata output's rectOfInterest is exact.
        scanner.setScanningRect(reticle, previewLayer: previewLayer)
    }

    // MARK: - Chrome

    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial.opacity(0.8))
                    .clipShape(Circle())
            }
            .accessibilityIdentifier("qrScannerClose")
            .accessibilityLabel("Close scanner")

            Spacer()

            if scanner.torchAvailable {
                Button(action: { scanner.toggleTorch() }) {
                    Image(systemName: scanner.torchEnabled ? "bolt.fill" : "bolt.slash.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(scanner.torchEnabled ? .yellow : .white)
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial.opacity(0.8))
                        .clipShape(Circle())
                }
            }
        }
    }

    @ViewBuilder
    private var bottomPanel: some View {
        if let message = scanner.errorMessage {
            VStack(spacing: 14) {
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.9))

                Button(action: openSettings) {
                    Label("Open Settings", systemImage: "gear")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(.white)
                        .foregroundColor(.black)
                        .clipShape(Capsule())
                }
            }
            .padding(18)
            .background(.ultraThinMaterial.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        } else if let value = scanner.scannedValue {
            VStack(spacing: 12) {
                Text("QR Code Found")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(value)
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundColor(.primary)
                    .lineLimit(4)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(10)
                    .background(Color(uiColor: .tertiarySystemFill).opacity(0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                HStack(spacing: 10) {
                    Button("Scan again") {
                        scanner.resumeScanning()
                        scanner.start()
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(uiColor: .tertiarySystemFill).opacity(0.8))
                    .foregroundColor(.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("qrScannerScanAgain")

                    Button("Use") {
                        onUse(value)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("qrScannerUse")
                }
            }
            .padding(16)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
        } else {
            Text("Point at a QR code")
                .font(.footnote.weight(.medium))
                .foregroundColor(.white.opacity(0.85))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial.opacity(0.7))
                .clipShape(Capsule())
        }
    }

    // MARK: - Reticle

    static func reticleRect(in size: CGSize) -> CGRect {
        let side = min(size.width, size.height) * 0.66
        return CGRect(
            x: (size.width - side) / 2,
            y: max(60, (size.height - side) / 2 - 40),
            width: side,
            height: side
        )
    }

    private func scrim(around rect: CGRect, in size: CGSize) -> some View {
        var path = Path()
        path.addRect(CGRect(origin: .zero, size: size))
        path.addRect(rect)
        return path.fill(
            Color.black.opacity(0.55),
            style: FillStyle(eoFill: true)
        )
    }

    private func reticleBrackets(for rect: CGRect) -> some View {
        let arm: CGFloat = min(rect.width, rect.height) * 0.16
        let inset: CGFloat = 1.5

        return ZStack {
            Rectangle()
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                .frame(width: rect.width - inset * 2, height: rect.height - inset * 2)
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)

            cornerBrackets(rect: rect, arm: arm)
        }
        .allowsHitTesting(false)
    }

    private func cornerBrackets(rect: CGRect, arm: CGFloat) -> some View {
        Path { path in
            let r = rect

            path.move(to: CGPoint(x: r.minX, y: r.minY + arm))
            path.addLine(to: CGPoint(x: r.minX, y: r.minY))
            path.addLine(to: CGPoint(x: r.minX + arm, y: r.minY))

            path.move(to: CGPoint(x: r.maxX - arm, y: r.minY))
            path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            path.addLine(to: CGPoint(x: r.maxX, y: r.minY + arm))

            path.move(to: CGPoint(x: r.maxX, y: r.maxY - arm))
            path.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            path.addLine(to: CGPoint(x: r.maxX - arm, y: r.maxY))

            path.move(to: CGPoint(x: r.minX + arm, y: r.maxY))
            path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            path.addLine(to: CGPoint(x: r.minX, y: r.maxY - arm))
        }
        .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
