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
    private var photoOutput: AVCapturePhotoOutput?
    private var photoDelegates: [PhotoDelegate] = []
    private var generation = 0

    /// The built-in camera when present; otherwise an external webcam or
    /// Continuity Camera (looked up each time, so cameras can come and go).
    static func preferredDevice() -> AVCaptureDevice? {
        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified).devices
        return devices.first { $0.deviceType == .builtInWideAngleCamera && $0.isConnected }
            ?? devices.first { $0.isConnected && !$0.isSuspended }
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
            let photo = AVCapturePhotoOutput()
            if session.canAddOutput(photo) { session.addOutput(photo) }
            session.commitConfiguration()
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.session = session   // the preview layer attaches now
                self.photoOutput = session.outputs.first { $0 is AVCapturePhotoOutput } as? AVCapturePhotoOutput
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
        photoOutput = nil
        guard let session else { return }
        self.session = nil
        queue.async {
            session.stopRunning()
            session.inputs.forEach(session.removeInput)
            session.outputs.forEach(session.removeOutput)
        }
    }

    /// Takes a photo and saves it as JPEG in ~/Pictures. `done` gets the
    /// file's URL (nil on failure) on the main thread.
    func capturePhoto(mirrored: Bool, done: @escaping (URL?) -> Void) {
        guard let output = photoOutput else { done(nil); return }
        let delegate = PhotoDelegate()
        delegate.finish = { [weak self, weak delegate] data in
            var saved: URL?
            if let data, let url = Self.photoURL() {
                if (try? data.write(to: url, options: .atomic)) != nil { saved = url }
            }
            DispatchQueue.main.async {
                self?.photoDelegates.removeAll { $0 === delegate }
                done(saved)
            }
        }
        photoDelegates.append(delegate)
        queue.async {
            if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = mirrored   // the photo matches what you see
            }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            output.capturePhoto(with: settings, delegate: delegate)
        }
    }

    /// "~/Pictures/Notch Mirror 2026-12-11 at 15.30.12.jpg", unique.
    static func photoURL() -> URL? {
        guard let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "Notch Mirror \(f.string(from: Date()))"
        var url = dir.appendingPathComponent(base + ".jpg")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) \(n).jpg"); n += 1
        }
        return url
    }
}

private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    var finish: (Data?) -> Void = { _ in }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        finish(error == nil ? photo.fileDataRepresentation() : nil)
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
