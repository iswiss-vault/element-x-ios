//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import SwiftUI

/// Vault — WhatsApp-style story camera: tap the shutter for a photo, hold it to record
/// a video (30s cap). Parity feature with the Android fork.
struct VaultStoryCameraView: View {
    let onCapture: (VaultPendingStoryMedia.Kind) -> Void
    let onPickFromGallery: () -> Void
    let onCancel: () -> Void

    @StateObject private var camera = VaultStoryCameraController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if camera.isAuthorized {
                VaultCameraPreview(session: camera.session)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 40))
                        .foregroundStyle(.white.opacity(0.7))
                    Text("Consenti l'accesso a fotocamera e microfono nelle Impostazioni per registrare una storia.")
                        .font(.compound.bodyMD)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            }

            VStack {
                topBar
                Spacer()
                if camera.isRecording {
                    recordingBadge
                        .padding(.bottom, 10)
                } else {
                    Text("Tocca per una foto, tieni premuto per un video")
                        .font(.compound.bodySM)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.bottom, 10)
                }
                bottomBar
            }
        }
        .statusBarHidden()
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: camera.capturedMedia) { _, newMedia in
            guard let newMedia else { return }
            onCapture(newMedia.kind)
        }
    }

    private var topBar: some View {
        HStack {
            Button { onCancel() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.black.opacity(0.35)))
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var recordingBadge: some View {
        HStack(spacing: 6) {
            Circle().fill(.red).frame(width: 8, height: 8)
            Text(String(format: "0:%02d", Int(camera.recordingSeconds)))
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(.black.opacity(0.45)))
    }

    private var bottomBar: some View {
        // WhatsApp-style balanced row: gallery left, shutter centre, lens flip right.
        // Top alignment + 13pt side padding lines the 52pt circles up with the 78pt shutter.
        HStack(alignment: .top) {
            sideButton(icon: "photo.on.rectangle.angled", label: "Galleria") { onPickFromGallery() }
                .padding(.top, 13)
            Spacer()
            shutterButton
            Spacer()
            sideButton(icon: "arrow.triangle.2.circlepath", label: "Ruota") { camera.flipCamera() }
                .padding(.top, 13)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 26)
    }

    private func sideButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.5), radius: 2)
            }
        }
        .disabled(camera.isRecording)
        .opacity(camera.isRecording ? 0 : 1)
    }

    private var shutterButton: some View {
        ZStack {
            // Outer ring doubles as the 30s recording progress.
            Circle()
                .stroke(.white.opacity(camera.isRecording ? 0.35 : 1), lineWidth: 5)
                .frame(width: 78, height: 78)
            if camera.isRecording {
                Circle()
                    .trim(from: 0, to: camera.recordingSeconds / VaultStoryCameraController.maxRecordingSeconds)
                    .stroke(.red, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 78, height: 78)
            }
            Circle()
                .fill(camera.isRecording ? .red : .white)
                .frame(width: camera.isRecording ? 38 : 64, height: camera.isRecording ? 38 : 64)
                .animation(.spring(duration: 0.25), value: camera.isRecording)
        }
        .contentShape(.circle)
        .onTapGesture { camera.capturePhoto() }
        .onLongPressGesture(minimumDuration: 0.3) {
            camera.startRecording()
        } onPressingChanged: { pressing in
            if !pressing, camera.isRecording {
                camera.stopRecording()
            }
        }
        .disabled(!camera.isAuthorized)
    }
}

/// The captured media handed back to the strip (photo data or video temp file).
struct VaultCapturedStoryMedia: Equatable {
    let id = UUID()
    let kind: VaultPendingStoryMedia.Kind

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

/// Session plumbing for the story camera. Runs entirely on the main actor: configuration is
/// fast enough at this scope, and it keeps the Swift 6 isolation story trivial.
final class VaultStoryCameraController: NSObject, ObservableObject {
    static let maxRecordingSeconds: Double = 30

    let session = AVCaptureSession()

    @Published var isAuthorized = false
    @Published var isRecording = false
    @Published var recordingSeconds: Double = 0
    @Published var capturedMedia: VaultCapturedStoryMedia?

    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var recordingTimer: Timer?
    private var usingFrontCamera = false

    func start() async {
        let cameraGranted = await AVCaptureDevice.requestAccess(for: .video)
        let micGranted = await AVCaptureDevice.requestAccess(for: .audio)
        isAuthorized = cameraGranted
        guard cameraGranted else { return }

        session.beginConfiguration()
        session.sessionPreset = .high

        if let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: camera),
           session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
        }
        if micGranted,
           let mic = AVCaptureDevice.default(for: .audio),
           let micInput = try? AVCaptureDeviceInput(device: mic),
           session.canAddInput(micInput) {
            session.addInput(micInput)
        }
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
            movieOutput.maxRecordedDuration = CMTime(seconds: Self.maxRecordingSeconds, preferredTimescale: 600)
            // .mp4 containers don't support movie fragments; without this the recording errors out.
            movieOutput.movieFragmentInterval = .invalid
            if let connection = movieOutput.connection(with: .video),
               movieOutput.availableVideoCodecTypes.contains(.h264) {
                // H.264 keeps the story playable on Android and the web without transcoding.
                movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.h264], for: connection)
            }
        }
        session.commitConfiguration()

        // Blocking (~300ms) but called from a .task on presentation, before any interaction.
        session.startRunning()
    }

    func stop() {
        recordingTimer?.invalidate()
        session.stopRunning()
    }

    func flipCamera() {
        guard let currentInput = videoInput else { return }
        usingFrontCamera.toggle()
        let position: AVCaptureDevice.Position = usingFrontCamera ? .front : .back
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let newInput = try? AVCaptureDeviceInput(device: camera) else { return }
        session.beginConfiguration()
        session.removeInput(currentInput)
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            videoInput = newInput
        } else {
            session.addInput(currentInput)
        }
        session.commitConfiguration()
    }

    func capturePhoto() {
        guard !isRecording else { return }
        let settings = photoOutput.availablePhotoCodecTypes.contains(.jpeg)
            ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            : AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    func startRecording() {
        guard !isRecording, session.isRunning else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vault-story-capture-\(UUID().uuidString).mp4")
        movieOutput.startRecording(to: url, recordingDelegate: self)
        isRecording = true
        recordingSeconds = 0
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                self.recordingSeconds += 0.1
            }
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        movieOutput.stopRecording()
    }

    private func finishRecording(url: URL, error: Error?) {
        recordingTimer?.invalidate()
        isRecording = false
        // Hitting the 30s cap surfaces as an error with a perfectly valid file attached.
        if let error, (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool != true {
            MXLog.error("Story video recording failed: \(error)")
            try? FileManager.default.removeItem(at: url)
            return
        }
        Task {
            let duration = (try? await AVURLAsset(url: url).load(.duration).seconds) ?? recordingSeconds
            capturedMedia = VaultCapturedStoryMedia(kind: .video(url, duration: duration, mimeType: "video/mp4"))
        }
    }
}

extension VaultStoryCameraController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        Task { @MainActor in
            guard let data else {
                MXLog.error("Story photo capture failed: \(String(describing: error))")
                return
            }
            capturedMedia = VaultCapturedStoryMedia(kind: .image(data))
        }
    }
}

extension VaultStoryCameraController: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in
            finishRecording(url: outputFileURL, error: error)
        }
    }
}

/// Live camera preview layer host.
struct VaultCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> VaultCameraPreviewLayerView {
        let view = VaultCameraPreviewLayerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: VaultCameraPreviewLayerView, context: Context) { }
}

final class VaultCameraPreviewLayerView: UIView {
    override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    // swiftlint:disable:next force_cast
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}
