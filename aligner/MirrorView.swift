import SwiftUI
@preconcurrency import AVFoundation
import UIKit
import os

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
                CameraPreview(
                    session: camera.session,
                    cornerRadius: ringLight ? 32 : 0,
                    onReady: { camera.startSessionIfReady() }
                )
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
            case .failed(let message):
                ContentUnavailableView(
                    "Camera Unavailable",
                    systemImage: "camera.badge.ellipsis",
                    description: Text(message)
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
    enum Status: Equatable {
        case unknown
        case authorized
        case denied
        case unavailable
        case failed(String)
    }

    private(set) var status: Status = .unknown
    private(set) var maxZoom: CGFloat = 1
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private let queue = DispatchQueue(label: "MirrorCamera.session")
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var observerTasks: [Task<Void, Never>] = []
    @ObservationIgnored nonisolated private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "aligner",
        category: "MirrorCamera"
    )

    func start() async {
        isActive = true
        let currentAuth = AVCaptureDevice.authorizationStatus(for: .video)
        Self.logger.info("Starting mirror camera; authStatus=\(currentAuth.rawValue, privacy: .public)")

        var granted = currentAuth == .authorized
        if currentAuth == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for: .video)
        }
        guard !Task.isCancelled, isActive else { return }
        guard granted else {
            Self.logger.info("Camera access denied")
            status = .denied
            return
        }

        startObservingSession()

        let session = session
        let configuredDevice: AVCaptureDevice? = await withCheckedContinuation { continuation in
            queue.async {
                let device = Self.configureSession(session)
                continuation.resume(returning: device)
            }
        }

        guard !Task.isCancelled, isActive else {
            stop()
            return
        }
        guard let device = configuredDevice else {
            Self.logger.error("No usable front camera device or input")
            status = .unavailable
            return
        }

        self.device = device
        // Cap digital zoom so the image doesn't get too blurry.
        maxZoom = max(min(device.activeFormat.videoMaxZoomFactor, 4), 1)
        isConfigured = true
        status = .authorized
        Self.logger.info("Configured front camera: \(device.localizedName, privacy: .public)")
    }

    /// Starts the session once the preview layer is in a window to avoid racing `startRunning()`.
    func startSessionIfReady() {
        guard isActive, isConfigured else { return }
        let session = session
        queue.async {
            guard !session.inputs.isEmpty else {
                Self.logger.error("Cannot start capture session: no inputs configured")
                return
            }
            guard !session.isRunning else { return }
            Self.logger.info("Starting AVCaptureSession")
            session.startRunning()
            Self.logger.info("AVCaptureSession running=\(session.isRunning, privacy: .public) interrupted=\(session.isInterrupted, privacy: .public)")
        }
    }

    func stop() {
        isActive = false
        for task in observerTasks { task.cancel() }
        observerTasks.removeAll()
        let session = session
        queue.async {
            guard session.isRunning else { return }
            Self.logger.info("Stopping AVCaptureSession")
            session.stopRunning()
        }
    }

    func setZoom(_ factor: CGFloat) {
        guard let device else { return }
        queue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = factor
            device.unlockForConfiguration()
        }
    }

    private func startObservingSession() {
        guard observerTasks.isEmpty else { return }
        let session = session
        let center = NotificationCenter.default

        observerTasks.append(Task { [weak self] in
            for await notification in center.notifications(named: AVCaptureSession.runtimeErrorNotification, object: session) {
                let error = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError
                Self.logger.error("Session runtime error: \(error?.localizedDescription ?? "unknown", privacy: .public) code=\(error?.code ?? -1, privacy: .public)")
                guard let self, self.isActive else { continue }
                if error?.code == AVError.mediaServicesWereReset.rawValue {
                    self.startSessionIfReady()
                } else {
                    self.status = .failed(error?.localizedDescription ?? "Unable to start the camera.")
                }
            }
        })

        observerTasks.append(Task {
            for await notification in center.notifications(named: AVCaptureSession.wasInterruptedNotification, object: session) {
                let reason = (notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue ?? -1
                Self.logger.info("Session interrupted reason=\(reason, privacy: .public)")
            }
        })

        observerTasks.append(Task { [weak self] in
            for await _ in center.notifications(named: AVCaptureSession.interruptionEndedNotification, object: session) {
                Self.logger.info("Session interruption ended")
                self?.startSessionIfReady()
            }
        })
    }

    nonisolated private static func configureSession(_ session: AVCaptureSession) -> AVCaptureDevice? {
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInWideAngleCamera, .builtInTrueDepthCamera, .builtInUltraWideCamera],
                mediaType: .video,
                position: .front
            ).devices.first

        guard let device else {
            logger.error("No front camera device found")
            return nil
        }

        if session.inputs.isEmpty {
            let input: AVCaptureDeviceInput
            do {
                input = try AVCaptureDeviceInput(device: device)
            } catch {
                logger.error("Failed to create AVCaptureDeviceInput: \(error.localizedDescription, privacy: .public)")
                return nil
            }

            session.beginConfiguration()
            if session.canSetSessionPreset(.high) {
                session.sessionPreset = .high
            }
            if session.canAddInput(input) {
                session.addInput(input)
            } else {
                logger.error("Cannot add front camera input to capture session")
            }
            session.commitConfiguration()
        }

        return session.inputs.isEmpty ? nil : device
    }
}

/// Hosts an `AVCaptureVideoPreviewLayer`; the front camera preview is mirrored like a real mirror.
private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let cornerRadius: CGFloat
    let onReady: () -> Void

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.cornerCurve = .continuous
        view.previewLayer.cornerRadius = cornerRadius
        view.previewLayer.masksToBounds = cornerRadius > 0
        view.previewLayer.session = session
        view.onWindowReady = onReady
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.previewLayer.cornerRadius = cornerRadius
        uiView.previewLayer.masksToBounds = cornerRadius > 0
        uiView.onWindowReady = onReady
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var onWindowReady: (() -> Void)?
        var previewLayer: AVCaptureVideoPreviewLayer {
            // `layerClass` guarantees the layer type.
            layer as! AVCaptureVideoPreviewLayer
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                onWindowReady?()
            }
        }
    }
}

#Preview {
    MirrorView()
}
