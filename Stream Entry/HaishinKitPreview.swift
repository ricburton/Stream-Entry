import AVFoundation
import HaishinKit
import SwiftUI
import UIKit

struct HaishinKitPreview: UIViewRepresentable {

    let mixer: MediaMixer

    func makeUIView(context: Context) -> MTHKView {
        let view = MTHKView(frame: .zero)
        view.videoGravity = .resizeAspectFill
        // UInt8.max renders the composed screen (all tracks + overlays),
        // rather than a single raw camera track.
        view.videoTrackId = UInt8.max

        Task {
            await mixer.addOutput(view)
        }

        return view
    }

    func updateUIView(_ uiView: MTHKView, context: Context) {}

    static func dismantleUIView(_ uiView: MTHKView, coordinator: ()) {
        uiView.removeFromSuperview()
    }
}
