import AVFoundation
import SwiftUI

/// Syncing with Devil Music on the computer over the home Wi-Fi: scan the QR code the computer shows (Settings,
/// Music profile, "Sync with phone"), or open it with the iPhone's own Camera app. The computer's library joins
/// this one and this one's liked songs and playlists are added there; nothing is replaced on either side.
struct DesktopSyncView: View {
    /// A code opened from outside the app (the Camera app): synced at once, without scanning.
    var initialLink: String?
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .asking

    enum Phase: Equatable { case asking, scanning, denied, syncing, done(String), failed(String) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                switch phase {
                case .asking, .syncing:
                    Spacer()
                    ProgressView()
                    if phase == .syncing { Text("Syncing with your computer\u{2026}").foregroundStyle(.secondary) }
                    Spacer()
                case .scanning:
                    QRScannerView { link in Task { await sync(link) } }
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 1))
                        .aspectRatio(1, contentMode: .fit)
                        .padding(.horizontal, 24)
                    Text("On the computer, open Devil Music, Settings, Music profile, choose Sync with phone and then iPhone. Then point the camera at the code. Both must be on the same Wi-Fi.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Spacer()
                case .denied:
                    Spacer()
                    Image(systemName: "camera.fill").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("Devil Music needs the camera to read the code. Allow it in the iPhone's Settings, or open the code with the Camera app.")
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(DevilGlassButtonStyle())
                    Spacer()
                case .done(let message):
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Color.devil)
                    Text(message).multilineTextAlignment(.center).padding(.horizontal, 24)
                    Spacer()
                case .failed(let message):
                    Spacer()
                    Image(systemName: "wifi.exclamationmark").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text(message).multilineTextAlignment(.center).padding(.horizontal, 24)
                    Button("Scan Again") { phase = .scanning }
                        .buttonStyle(DevilGlassButtonStyle())
                    Spacer()
                }
            }
            .padding(.top, 12)
            .navigationTitle("Sync with Computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .task {
            if let initialLink {
                await sync(initialLink)
            } else {
                phase = await AVCaptureDevice.requestAccess(for: .video) ? .scanning : .denied
            }
        }
    }

    private func sync(_ link: String) async {
        guard phase != .syncing else { return }
        phase = .syncing
        switch await library.syncDesktop(link) {
        case .success(let summary):
            phase = .done(String(localized: "Synced. From the computer: \(Int(summary.receivedLiked)) liked songs, \(Int(summary.receivedPlaylists)) playlists, \(Int(summary.receivedCollections)) albums and artists. Your liked songs and playlists were added there."))
        case .failure(let message):
            phase = .failed(message.text)
        }
    }
}

/// The camera, reading QR codes; reports the first Devil Music sync code it sees.
struct QRScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var found = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            view.layer.addSublayer(layer)
            preview = layer
            let session = self.session
            DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            let session = self.session
            DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
        }

        nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let code = (metadataObjects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, code.hasPrefix("devilmusic://sync") else { return }
            DispatchQueue.main.async { [weak self] in self?.report(code) }
        }

        private func report(_ code: String) {
            guard !found else { return }
            found = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onCode?(code)
        }
    }
}

/// A sync code opened from outside the app, for the sheet.
struct SyncLink: Identifiable {
    let id = UUID()
    let link: String
}

/// Words for a failure, as an Error the Result can carry.
struct SyncFailure: Error {
    let text: String
}
