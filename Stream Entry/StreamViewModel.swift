import AVFoundation
import Combine
import HaishinKit
import RTMPHaishinKit
import SwiftUI

private let appGroupID = "group.com.explore.StreamEntry"
private let rtmpUrlKey = "rtmpUrl"
private let streamKeyKey = "streamKey"

// MARK: - Enums

enum StreamOrientation: String, CaseIterable {
    case portrait = "Portrait"
    case landscape = "Landscape"

    var videoSize: CGSize {
        switch self {
        case .portrait:  return CGSize(width: 720, height: 1280)
        case .landscape: return CGSize(width: 1280, height: 720)
        }
    }
}

enum CameraLayout: String, CaseIterable {
    case pip = "PiP"
    case split = "Split"

    var icon: String {
        switch self {
        case .pip:   return "pip"
        case .split: return "rectangle.split.2x1"
        }
    }
}

@MainActor
final class StreamViewModel: ObservableObject {

    // MARK: - Shared UserDefaults

    private let sharedDefaults = UserDefaults(suiteName: appGroupID)

    // MARK: - Published State

    @Published var rtmpUrl: String = "rtmp://ca.pscp.tv:80/x" {
        didSet { sharedDefaults?.set(rtmpUrl, forKey: rtmpUrlKey) }
    }
    @Published var streamKey: String = "" {
        didSet { sharedDefaults?.set(streamKey, forKey: streamKeyKey) }
    }
    @Published var isStreaming: Bool = false
    @Published var connectionStatus: String = "Idle"
    @Published var isMultiCamSupported: Bool = true

    @Published var orientation: StreamOrientation = .portrait {
        didSet {
            guard oldValue != orientation else { return }
            Task { await applyLayout() }
        }
    }
    @Published var cameraLayout: CameraLayout = .pip {
        didSet {
            guard oldValue != cameraLayout else { return }
            Task { await applyLayout() }
        }
    }

    // MARK: - HaishinKit Components

    let mixer = MediaMixer(captureSessionMode: .multi)
    private var connection = RTMPConnection()
    private var stream: RTMPStream?

    // MARK: - Screen Objects

    private var frontTrackObject: VideoTrackScreenObject?
    private var layoutConfigured = false

    // MARK: - Init

    init() {
        // Restore saved RTMP settings from shared App Group
        if let savedUrl = sharedDefaults?.string(forKey: rtmpUrlKey), !savedUrl.isEmpty {
            rtmpUrl = savedUrl
        }
        if let savedKey = sharedDefaults?.string(forKey: streamKeyKey), !savedKey.isEmpty {
            streamKey = savedKey
        }
        // Persist the default URL on first launch
        sharedDefaults?.set(rtmpUrl, forKey: rtmpUrlKey)

        #if targetEnvironment(simulator)
        isMultiCamSupported = false
        connectionStatus = "Simulator detected - camera unavailable"
        #else
        if !AVCaptureMultiCamSession.isMultiCamSupported {
            isMultiCamSupported = false
            connectionStatus = "Multi-cam not supported on this device"
        }
        #endif
    }

    // MARK: - Camera & Audio Setup

    func setupCaptureDevices() async {
        guard isMultiCamSupported else { return }

        // Attach audio
        do {
            try await mixer.attachAudio(AVCaptureDevice.default(for: .audio))
        } catch {
            connectionStatus = "Audio attach failed: \(error.localizedDescription)"
        }

        // Attach back camera on track 0 (main)
        do {
            let backCamera = AVCaptureDevice.default(
                .builtInWideAngleCamera, for: .video, position: .back
            )
            try await mixer.attachVideo(backCamera, track: 0) { videoUnit in
                videoUnit.isVideoMirrored = false
            }
        } catch {
            connectionStatus = "Back camera failed: \(error.localizedDescription)"
        }

        // Attach front camera on track 1 (PiP / split)
        do {
            let frontCamera = AVCaptureDevice.default(
                .builtInWideAngleCamera, for: .video, position: .front
            )
            try await mixer.attachVideo(frontCamera, track: 1) { videoUnit in
                videoUnit.isVideoMirrored = true
            }
        } catch {
            connectionStatus = "Front camera failed: \(error.localizedDescription)"
        }

        // Apply the initial layout (PiP portrait by default)
        await applyLayout()

        // Start the capture pipeline
        await mixer.startRunning()
        connectionStatus = "Cameras ready"
    }

    // MARK: - Layout Configuration

    func applyLayout() async {
        let mixer = self.mixer
        let layout = cameraLayout
        let orient = orientation
        let screenSize = orient.videoSize

        // Capture current front track ref before entering ScreenActor
        let existingFront = frontTrackObject

        let newFront = await { @ScreenActor in
            // Remove existing front camera overlay if present
            if let existing = existingFront {
                mixer.screen.removeChild(existing)
            }

            // Set the screen (composition canvas) size
            mixer.screen.size = screenSize
            mixer.screen.backgroundColor = UIColor.black.cgColor

            // Create the front camera track object
            let front = VideoTrackScreenObject()
            front.track = 1

            switch layout {
            case .pip:
                // PiP: small rounded overlay in bottom-right
                front.cornerRadius = 16.0
                front.horizontalAlignment = .right
                front.verticalAlignment = .bottom
                front.layoutMargin = UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 20)
                if orient == .portrait {
                    front.size = CGSize(width: 160, height: 213)
                } else {
                    front.size = CGSize(width: 213, height: 160)
                }

            case .split:
                // Split: front camera takes one half, back camera (track 0) fills the other
                front.cornerRadius = 0
                if orient == .portrait {
                    // Front on top half
                    front.horizontalAlignment = .left
                    front.verticalAlignment = .top
                    front.layoutMargin = .zero
                    front.size = CGSize(width: screenSize.width, height: screenSize.height / 2)
                } else {
                    // Front on left half
                    front.horizontalAlignment = .left
                    front.verticalAlignment = .top
                    front.layoutMargin = .zero
                    front.size = CGSize(width: screenSize.width / 2, height: screenSize.height)
                }
            }

            try? mixer.screen.addChild(front)
            return front
        }()

        frontTrackObject = newFront

        // Configure back camera (track 0) as main track
        var mixerSettings = await mixer.videoMixerSettings
        mixerSettings.mainTrack = 0
        await mixer.setVideoMixerSettings(mixerSettings)

        layoutConfigured = true
    }

    // MARK: - RTMP Streaming

    func startStreaming() async {
        guard !rtmpUrl.isEmpty, !streamKey.isEmpty else {
            connectionStatus = "Enter RTMP URL and Stream Key"
            return
        }

        connectionStatus = "Connecting..."
        let rtmpStream = RTMPStream(connection: connection)
        stream = rtmpStream

        // Configure video encoding to match orientation
        let videoSize = orientation.videoSize
        var videoSettings = await rtmpStream.videoSettings
        videoSettings.bitRate = 2_500_000
        videoSettings.videoSize = videoSize
        try? await rtmpStream.setVideoSettings(videoSettings)

        // Configure audio encoding
        var audioSettings = await rtmpStream.audioSettings
        audioSettings.bitRate = 128_000
        try? await rtmpStream.setAudioSettings(audioSettings)

        // Wire the mixer output into the RTMP stream
        await mixer.addOutput(rtmpStream)

        do {
            _ = try await connection.connect(rtmpUrl)
            _ = try await rtmpStream.publish(streamKey)
            isStreaming = true
            connectionStatus = "Live"
        } catch RTMPConnection.Error.requestFailed(let response) {
            connectionStatus = "Connection failed: \(response)"
            isStreaming = false
        } catch RTMPStream.Error.requestFailed(let response) {
            connectionStatus = "Publish failed: \(response)"
            isStreaming = false
        } catch {
            connectionStatus = "Error: \(error.localizedDescription)"
            isStreaming = false
        }
    }

    func stopStreaming() async {
        do {
            _ = try await stream?.close()
            _ = try await connection.close()
        } catch {
            connectionStatus = "Stop error: \(error.localizedDescription)"
        }
        if let rtmpStream = stream {
            await mixer.removeOutput(rtmpStream)
        }
        stream = nil
        isStreaming = false
        connectionStatus = "Disconnected"
    }
}
