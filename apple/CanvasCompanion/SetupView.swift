import CanvasKit
import SwiftUI

/// Connect to Canvas with a school address and a personal access token. Mirrors src/renderer/src/Setup.tsx.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    let message: String?
    /// Set when the form is opened as settings over another screen: adds Cancel, and closes
    /// after connecting or disconnecting.
    var onClose: (() -> Void)? = nil

    @State private var address = ""
    @State private var token = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Text("Canvas Companion reads your courses with a personal access token. It's kept in your Keychain on this device and is only ever sent to your school's Canvas site.")
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField("Canvas address", text: $address, prompt: Text("yourschool.instructure.com"))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    #endif
                    .accessibilityIdentifier("address")
            } header: {
                Text("Canvas address")
            } footer: {
                Text("The address you see in your browser when you're on Canvas.")
            }

            Section("Access token") {
                SecureField("Access token", text: $token, prompt: Text("Paste your token"))
                    .accessibilityIdentifier("token")
            }

            Section {
                DisclosureGroup("How do I get a token?") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. In Canvas, open **Account → Settings**.")
                        Text("2. Under **Approved Integrations**, click **+ New Access Token**.")
                        Text("3. Give it a purpose like \"Canvas Companion\", then click **Generate Token**.")
                        Text("4. Copy the token right away (Canvas only shows it once) and paste it above.")
                    }
                    .font(.callout)
                    .padding(.vertical, 4)
                }
            }

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    Task { await connect() }
                } label: {
                    HStack {
                        Text(busy ? "Checking…" : "Connect")
                        if busy { ProgressView().controlSize(.small) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || address.isEmpty || token.isEmpty)
            }

            if model.savedBaseURL != nil {
                Section {
                    Button("Disconnect", role: .destructive) {
                        model.disconnect()
                        onClose?()
                    }
                    .disabled(busy)
                } footer: {
                    Text("Removes your token from this device.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .navigationTitle("Connect to Canvas")
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onClose).disabled(busy)
                }
            }
        }
        .onAppear {
            if address.isEmpty, let saved = model.savedBaseURL {
                // Just the host for a normal https site; the whole address for a local test server.
                address = saved.scheme == "https" && saved.port == nil ? saved.host() ?? "" : saved.absoluteString
            }
            error = message
        }
    }

    private func connect() async {
        busy = true
        error = nil
        if let problem = await model.connect(address: address, token: token) {
            error = problem
        } else {
            token = ""
            onClose?()
        }
        busy = false
    }
}

/// The connect form as a sheet over another screen, with a way back.
struct SettingsSheet: View {
    @Binding var isPresented: Bool

    var body: some View {
        NavigationStack {
            SetupView(message: nil, onClose: { isPresented = false })
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }
}

#Preview {
    NavigationStack { SetupView(message: nil) }
        .environment(AppModel(store: InMemoryCredentialStore(), cache: nil))
}
