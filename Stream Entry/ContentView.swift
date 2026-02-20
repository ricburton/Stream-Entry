import SwiftUI

struct ContentView: View {

    @StateObject private var viewModel = StreamViewModel()
    @State private var showSettings: Bool = true

    var body: some View {
        ZStack {
            // Full-screen camera preview
            HaishinKitPreview(mixer: viewModel.mixer)
                .ignoresSafeArea()

            // UI overlay
            VStack {
                // Status bar
                statusBar

                Spacer()

                // Bottom controls
                VStack(spacing: 16) {
                    if showSettings {
                        streamSettings
                    }
                    controlButtons
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
        .task {
            await viewModel.setupCaptureDevices()
        }
    }

    // MARK: - Status Bar

    private var statusBar: some View {
        HStack {
            Circle()
                .fill(viewModel.isStreaming ? Color.red : Color.gray)
                .frame(width: 10, height: 10)
            Text(viewModel.connectionStatus)
                .font(.caption)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.top, 8)
    }

    // MARK: - Stream Settings

    private var streamSettings: some View {
        VStack(spacing: 16) {
            // RTMP fields
            VStack(spacing: 12) {
                TextField("RTMP URL", text: $viewModel.rtmpUrl)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(.body, design: .monospaced))

                SecureField("Stream Key", text: $viewModel.streamKey)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(.body, design: .monospaced))
            }

            // Orientation picker
            HStack {
                Text("Orientation")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Orientation", selection: $viewModel.orientation) {
                    ForEach(StreamOrientation.allCases, id: \.self) { orient in
                        Text(orient.rawValue).tag(orient)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }

            // Layout picker
            HStack {
                Text("Layout")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Layout", selection: $viewModel.cameraLayout) {
                    ForEach(CameraLayout.allCases, id: \.self) { layout in
                        Label(layout.rawValue, systemImage: layout.icon).tag(layout)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Control Buttons

    private var controlButtons: some View {
        HStack(spacing: 16) {
            // Toggle settings visibility
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showSettings.toggle()
                }
            } label: {
                Image(systemName: showSettings ? "chevron.down" : "gear")
                    .font(.title3)
                    .frame(width: 50, height: 50)
                    .background(.ultraThinMaterial, in: Circle())
            }

            // Go Live / Stop
            Button {
                Task {
                    if viewModel.isStreaming {
                        await viewModel.stopStreaming()
                    } else {
                        showSettings = false
                        await viewModel.startStreaming()
                    }
                }
            } label: {
                Text(viewModel.isStreaming ? "Stop" : "Go Live")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        viewModel.isStreaming ? Color.red : Color.blue,
                        in: RoundedRectangle(cornerRadius: 12)
                    )
            }
        }
    }
}
