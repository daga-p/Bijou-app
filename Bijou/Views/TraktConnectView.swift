import SwiftUI
import UIKit

/// Trakt device sign-in: show a short code, the user enters it on Trakt's activate page,
/// and we poll until Trakt confirms. Then the history import starts.
struct TraktConnectView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var onConnected: () -> Void

    @State private var code: TraktClient.DeviceCode?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                BijouTile(size: 72)
                Text("Connect Trakt").font(Velvet.display(.title2))
                Text("Bijou reads what you've watched on Trakt to improve your picks. It never posts anything to your account.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                if let code {
                    VStack(spacing: 12) {
                        Text("1. Open Trakt and sign in").font(.subheadline)
                        Button {
                            if let url = URL(string: code.verificationUrl) { openURL(url) }
                        } label: {
                            Label("Open \(code.verificationUrl.replacingOccurrences(of: "https://", with: ""))", systemImage: "safari")
                        }
                        .buttonStyle(.borderedProminent)

                        Text("2. Enter this code").font(.subheadline).padding(.top, 8)
                        Text(code.userCode)
                            .font(.system(size: 40, weight: .bold, design: .monospaced))
                            .kerning(4)
                            .textSelection(.enabled)
                            .accessibilityLabel("Code \(code.userCode.map(String.init).joined(separator: " "))")
                        Button("Copy code") { UIPasteboard.general.string = code.userCode }
                            .font(.subheadline)

                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Waiting for Trakt…").foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                    }
                } else if error == nil {
                    ProgressView("Getting a code…")
                }

                if let error {
                    Text(error).foregroundStyle(.orange).multilineTextAlignment(.center)
                    Button("Try again") { self.error = nil; code = nil; attempt += 1 }
                        .buttonStyle(.bordered)
                }

                Spacer()
                Text("Free Trakt accounts can connect one app at a time.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(24)
            .toolbar { Button("Cancel") { dismiss() } }
        }
        .task(id: attempt) { await signIn() }
    }

    private func signIn() async {
        guard let trakt = store.trakt else { return }
        do {
            let code = try await trakt.requestDeviceCode()
            self.code = code
            var interval = max(code.interval, 1)
            let deadline = Date.now.addingTimeInterval(TimeInterval(code.expiresIn))
            while Date.now < deadline {
                try await Task.sleep(for: .seconds(interval))
                switch try await trakt.poll(code) {
                case .pending: continue
                case .slowDown: interval += 1
                case .token(let token):
                    store.connectTrakt(with: token)
                    onConnected()
                    dismiss()
                    return
                }
            }
            throw TraktClient.TraktError.codeExpired
        } catch is CancellationError {
            // Sheet closed: stop polling quietly.
        } catch {
            self.error = error.localizedDescription
        }
    }
}
