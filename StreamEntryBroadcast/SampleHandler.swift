import HaishinKit
import RTMPHaishinKit
import ReplayKit

private let appGroupID = "group.com.explore.StreamEntry"
private let rtmpUrlKey = "rtmpUrl"
private let streamKeyKey = "streamKey"

class SampleHandler: RPBroadcastSampleHandler {

    private let connection = RTMPConnection()
    private lazy var stream = RTMPStream(connection: connection)

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        let defaults = UserDefaults(suiteName: appGroupID)
        let rtmpUrl = defaults?.string(forKey: rtmpUrlKey) ?? ""
        let streamKey = defaults?.string(forKey: streamKeyKey) ?? ""

        guard !rtmpUrl.isEmpty, !streamKey.isEmpty else {
            let error = NSError(
                domain: "StreamEntry",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "RTMP URL or Stream Key not set. Open the app first."]
            )
            finishBroadcastWithError(error)
            return
        }

        Task {
            // Configure video encoding
            var videoSettings = await stream.videoSettings
            videoSettings.bitRate = 2_500_000
            videoSettings.videoSize = CGSize(width: 1280, height: 720)
            try? await stream.setVideoSettings(videoSettings)

            // Configure audio encoding
            var audioSettings = await stream.audioSettings
            audioSettings.bitRate = 128_000
            try? await stream.setAudioSettings(audioSettings)

            do {
                _ = try await connection.connect(rtmpUrl)
                _ = try await stream.publish(streamKey)
            } catch {
                finishBroadcastWithError(error)
            }
        }
    }

    override func broadcastPaused() {
        Task {
            _ = try? await stream.pause(true)
        }
    }

    override func broadcastResumed() {
        Task {
            _ = try? await stream.pause(false)
        }
    }

    override func broadcastFinished() {
        Task {
            _ = try? await stream.close()
            _ = try? await connection.close()
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        Task {
            switch sampleBufferType {
            case .video:
                await stream.append(sampleBuffer)
            case .audioApp:
                await stream.append(sampleBuffer)
            case .audioMic:
                await stream.append(sampleBuffer)
            @unknown default:
                break
            }
        }
    }
}
