import SwiftUI
@preconcurrency import AVFoundation
import UIKit

/// Full-screen front-camera "mirror" for changing aligners and brushing teeth.
struct MirrorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var camera = MirrorCamera()
    @State private var ringLight = false
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var originalBrightness: CGFloat?

    var body: some View {
        ZStack {
            (ringLight ? Color.white : Color.black)
                .ignoresSafeArea()

            switch camera.status {
            case .authorized:
                CameraPreview(session: camera.session)
                    .clipShape(.rect(cornerRadius: ringLight ? 32 : 0))
                    .padding(ringLight ? 28 : 0)
                    .ignoresSafeArea(edges: ringLight ? [] : .all)
                    .gesture(magnification)
            case .denied:
                ContentUnavailableView {
                    Label("No Camera Access", systemImage: "camera.fill")
                } description: {
                    Text("Allow camera access in Settings to use the mirror.")
                } actions: {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                .foregroundStyle(.white)
            case .unavailable:
                ContentUnavailableView(
                    "Camera Unavailable",
                    systemImage: "camera.badge.ellipsis",
                    description: Text("The front camera isn't available on this device.")
                )
                .foregroundStyle(.white)
            case .unknown:
                ProgressView()
                    .tint(.white)
            }
        }
        .overlay(alignment: .top) { controls }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task { await camera.start() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            camera.stop()
            setRingLight(false)
        }
        .onChange(of: zoom) { _, newValue in camera.setZoom(newValue) }
    }

    private var controls: some View {
        HStack {
            Button {
                setRingLight(!ringLight)
            } label: {
                Image(systemName: ringLight ? "lightbulb.fill" : "lightbulb")
                    .font(.title2)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(ringLight ? "Turn Off Light" : "Turn On Light")

            Spacer()

            if zoom > 1.01 {
                Button {
                    zoom = 1
                    baseZoom = 1
                } label: {
                    Text("\(zoom, format: .number.precision(.fractionLength(1)))×")
                }
                .font(.headline)
                .accessibilityLabel("Reset Zoom")
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.title2)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
        }
        .buttonStyle(.glass)
        .padding(.horizontal)
        .padding(.top, 8)
    }

    /// Pinch to zoom in on the teeth.
    private var magnification: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                zoom = min(max(baseZoom * value.magnification, 1), camera.maxZoom)
            }
            .onEnded { _ in baseZoom = zoom }
    }

    /// The "ring light" fills the edges with white and maxes out screen brightness
    /// so teeth are well lit in a dark bathroom.
    private func setRingLight(_ on: Bool) {
        guard let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else {
            ringLight = on
            return
        }
        if on {
            if originalBrightness == nil { originalBrightness = screen.brightness }
            screen.brightness = 1
        } else if let originalBrightness {
            screen.brightness = originalBrightness
            self.originalBrightness = nil
        }
        withAnimation { ringLight = on }
    }
}

/// Owns the capture session for the front camera.
@Observable
final class MirrorCamera {
    enum Status { case unknown, authorized, denied, unavailable }

    private(set) var status: Status = .unknown
    private(set) var maxZoom: CGFloat = 1
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private let queue = DispatchQueue(label: "MirrorCamera.session")

    func start() async {
        var granted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for: .video)
        }
        guard granted else {
            status = .denied
            return
        }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device) else {
            status = .unavailable
            return
        }

        self.device = device
        // Cap digital zoom so the image doesn't get too blurry.
        maxZoom = min(device.activeFormat.videoMaxZoomFactor, 4)

        let session = session
        if session.inputs.isEmpty {
            session.beginConfiguration()
            session.sessionPreset = .high
            if session.canAddInput(input) { session.addInput(input) }
            session.commitConfiguration()
        }
        status = .authorized
        queue.async { session.startRunning() }
    }

    func stop() {
        let session = session
        queue.async { session.stopRunning() }
    }

    func setZoom(_ factor: CGFloat) {
        guard let device else { return }
        queue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = factor
            device.unlockForConfiguration()
        }
    }
}

/// Hosts an `AVCaptureVideoPreviewLayer`; the front camera preview is mirrored like a real mirror.
private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer {
            // `layerClass` guarantees the layer type.
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}

#Preview {
    MirrorView()
}
