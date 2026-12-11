//
//  CameraMirror.swift
//  MacShift
//
//  Live view of the built-in FaceTime camera through AVFoundation. A session
//  exists only while the mirror is open: it is created on open and torn
//  down completely on close, so the camera (and its green indicator) is on
//  exactly as long as the mirror is visible. Nothing is recorded: frames go
//  straight from the camera to a preview layer on screen.
//

import AppKit
import AVFoundation
import SwiftUI

final class CameraMirror: ObservableObject {
    enum State: Equatable { case idle, starting, running, denied, unavailable }

    @Published private(set) var state: State = .idle
    @Published private(set) var session: AVCaptureSession?

    private let queue = DispatchQueue(label: "MacShift.Camera", qos: .userInitiated)
    private var generation = 0

    /// The built-in camera when present (not Continuity Camera or external
    /// webcams); with the lid closed, whatever camera macOS offers.
    static func preferredDevice() -> AVCaptureDevice? {
        let builtIn = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices
        return builtIn.first ?? AVCaptureDevice.default(for: .video)
    }

    func start() {
        generation += 1
        let current = generation
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            state = .starting
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    guard self.generation == current else { return }
                    if granted { self.start() } else { self.state = .denied }
                }
            }
            return
        default:
            state = .denied
            return
        }

        state = .starting
        queue.async { [weak self] in
            guard let device = Self.preferredDevice(),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                DispatchQueue.main.async { if self?.generation == current { self?.state = .unavailable } }
                return
            }
            let session = AVCaptureSession()
            session.beginConfiguration()
            // 640×480 matches the 4:3 view at 2× and keeps latency and
            // power low; higher presets add nothing at this size.
            session.sessionPreset = session.canSetSessionPreset(.vga640x480) ? .vga640x480 : .high
            if session.canAddInput(input) { session.addInput(input) }
            session.commitConfiguration()
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.session = session   // the preview layer attaches now
                self.queue.async {
                    session.startRunning()
                    DispatchQueue.main.async {
                        guard self.generation == current else { session.stopRunning(); return }
                        self.state = session.isRunning ? .running : .unavailable
                    }
                }
            }
        }
    }

    /// Stops the camera and releases the session.
    func stop() {
        generation += 1
        state = .idle
        guard let session else { return }
        self.session = nil
        queue.async {
            session.stopRunning()
            session.inputs.forEach(session.removeInput)
        }
    }
}

/// The preview layer in an NSView, mirrored horizontally like a real mirror.
struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession?
    let mirrored: Bool

    func makeNSView(context: Context) -> PreviewView { PreviewView() }

    func updateNSView(_ view: PreviewView, context: Context) {
        view.update(session: session, mirrored: mirrored)
    }

    final class PreviewView: NSView {
        private let preview = AVCaptureVideoPreviewLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
            preview.videoGravity = .resizeAspectFill
            layer?.addSublayer(preview)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            preview.frame = bounds
            CATransaction.commit()
        }

        func update(session: AVCaptureSession?, mirrored: Bool) {
            if preview.session !== session { preview.session = session }
            if let connection = preview.connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = mirrored
            }
        }
    }
}
