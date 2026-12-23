import AVKit
import CanvasKit
import SwiftUI
import WebKit

// Pictures, videos and recordings inside a `RichText`. Pictures in Canvas load by themselves.
// Anything from another site waits for a tap, because loading it tells that site you're reading
// the page. Videos always wait. Whatever can't be shown is still a link.

struct CanvasMediaView: View {
    let media: CanvasMedia
    let library: MediaLibrary

    var body: some View {
        switch media.kind {
        case .image: PictureView(media: media, library: library)
        case .video, .audio: PlayerView(media: media, library: library)
        }
    }
}

// MARK: - Pictures

private struct PictureView: View {
    @Environment(\.openURL) private var openURL
    let media: CanvasMedia
    let library: MediaLibrary

    @State private var image: CGImage?
    /// You chose to show a picture from another site.
    @State private var isAllowed = false
    @State private var failed = false

    var body: some View {
        content.task(id: isAllowed) {
            guard library.mayLoad(media) else { return }
            do throws(CanvasError) {
                image = try await library.image(media)
            } catch {
                failed = !error.isCancelled
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let image = image ?? library.loadedImage(media) {
            if media.isLinked {
                Button { openURL(media.link) } label: { picture(image) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens a link in your browser")
            } else {
                picture(image)
            }
        } else if failed {
            MediaLink(media: media, note: "The picture couldn't be loaded here.")
        } else if isAllowed || library.mayLoad(media) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.1))
                .frame(maxWidth: media.width ?? .infinity)
                .frame(height: 120)
                .overlay { ProgressView().controlSize(.small) }
                .accessibilityLabel("Loading \(media.label)")
        } else {
            MediaCard(media: media, systemImage: "photo", action: "Show", detail: "From \(media.site ?? "another site")") {
                library.allow(media)
                isAllowed = true
            }
        }
    }

    private func picture(_ image: CGImage) -> some View {
        PictureSize(width: media.width ?? Double(image.width), ratio: Double(image.height) / Double(max(image.width, 1))) {
            Image(decorative: image, scale: 1).resizable()
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement()
        .accessibilityLabel(media.name ?? "Image")
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(media.isDecorative && !media.isLinked)
    }
}

/// As wide as the picture, or as the space there is, and as tall as that makes it. In a table,
/// where the height isn't known yet, a frame would keep the picture's full height.
private struct PictureSize: Layout {
    let width: Double
    let ratio: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fitted = min(width, proposal.width ?? width)
        return CGSize(width: fitted, height: fitted * ratio)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

// MARK: - Videos and recordings

private struct PlayerView: View {
    let media: CanvasMedia
    let library: MediaLibrary

    private enum Stage {
        case waiting, loading, failed
        case playing(AVPlayer)
        case listening(AVPlayer, length: Double)
        case embedded(EmbeddedPlayer)
    }

    @State private var stage = Stage.waiting

    var body: some View {
        switch stage {
        case .waiting:
            MediaCard(media: media, systemImage: media.kind == .audio ? "waveform" : "play.rectangle.fill", action: "Play", detail: detail) {
                start()
            }
        case .loading:
            // Leaving the page cancels this, so nothing starts playing once you've gone.
            Group {
                if media.kind == .audio {
                    ProgressView().padding(12)
                } else {
                    frame { ProgressView().tint(.white) }
                }
            }
            .task { await load() }
        case .playing(let player):
            frame { FilePlayerView(player: player) }
        case .listening(let player, let length):
            AudioPlayerView(player: player, length: length, name: media.name ?? media.label)
        case .embedded(let player):
            frame { EmbeddedPlayerView(player: player) }
        case .failed:
            MediaLink(media: media, note: "It couldn't be played here.")
        }
    }

    private var detail: String {
        if case .player(let player) = media.source { return "Plays from \(player.service)" }
        return media.site.map { "Plays from \($0)" } ?? "In Canvas"
    }

    private func frame(@ViewBuilder _ content: () -> some View) -> some View {
        let ratio = if let width = media.width, let height = media.height, height > 0 { min(max(width / height, 0.5), 3) } else { 16.0 / 9 }
        return Color.black
            .aspectRatio(ratio, contentMode: .fit)
            .overlay { content() }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .frame(idealWidth: 320, maxWidth: 640)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(media.label)
    }

    private func start() {
        if case .player(let player) = media.source {
            stage = .embedded(player)
        } else {
            stage = .loading
        }
    }

    private func load() async {
        do {
            let asset = AVURLAsset(url: try await library.address(of: media))
            let isPlayable = try await asset.load(.isPlayable)
            guard !Task.isCancelled else { return stage = .waiting }
            guard isPlayable else { return stage = .failed }
            #if os(iOS)
            // So a lecture can be heard with the phone on silent.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            #endif
            let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            if media.kind == .audio {
                let length = (try? await asset.load(.duration).seconds) ?? 0
                guard !Task.isCancelled else { return stage = .waiting }
                stage = .listening(player, length: length.isFinite ? length : 0)
            } else {
                stage = .playing(player)
            }
            player.play()
        } catch {
            stage = Task.isCancelled ? .waiting : .failed
        }
    }
}

/// AVKit's own player. SwiftUI's VideoPlayer has no full screen on iPhone and iPad, and crashes a Mac
/// app that doesn't otherwise use AVKit. It pauses when its page goes away, but not in full screen.
private struct FilePlayerView {
    let player: AVPlayer
}

#if os(macOS)
extension FilePlayerView: NSViewRepresentable {
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.showsFullScreenToggleButton = true
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player?.pause() }
}
#else
extension FilePlayerView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) { controller.player?.pause() }
}
#endif

/// A recording with no picture: play and pause, where it's up to, and a slider to move around in it.
private struct AudioPlayerView: View {
    let player: AVPlayer
    let length: Double
    let name: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let time = min(max(player.currentTime().seconds, 0), max(length, 0))
            let isPlaying = player.timeControlStatus != .paused
            HStack(spacing: 12) {
                Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                    if isPlaying { return player.pause() }
                    if length > 0, time >= length - 0.3 { player.seek(to: .zero) }
                    player.play()
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .frame(minWidth: 32, minHeight: 32)
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).fontWeight(.medium)
                    if length > 0 {
                        Slider(value: Binding { time } set: { player.seek(to: CMTime(seconds: $0, preferredTimescale: 600)) }, in: 0...length)
                            .accessibilityLabel("Position")
                            .accessibilityValue(Self.clock(time))
                        Text("\(Self.clock(time)) of \(Self.clock(length))")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .frame(idealWidth: 280, maxWidth: 640)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .onDisappear { player.pause() }
    }

    /// "1:05", "1:02:05".
    private static func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// YouTube won't play without an address for the page its player is on. This one is made up, so it
/// says nothing about you or your school.
private let playerPage = URL(string: "https://canvas-companion.invalid/")!

/// A YouTube or Vimeo player. This is the app's only web view. It holds that one player, never the
/// instructor's page, and it forgets everything when it goes away. Links in it open in the browser.
@MainActor
private struct EmbeddedPlayerView {
    @Environment(\.openURL) private var openURL
    let player: EmbeddedPlayer

    private func makeWebView(_ coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // You already tapped Play.
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        #endif
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = coordinator
        view.uiDelegate = coordinator
        let source = player.url.absoluteString.replacing("&", with: "&amp;")
        view.loadHTMLString("""
            <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
            <style>html, body { margin: 0; height: 100%; background: #000 } iframe { border: 0; width: 100%; height: 100%; display: block }</style>
            <iframe src="\(source)" allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowfullscreen
              referrerpolicy="strict-origin-when-cross-origin"></iframe>
            """, baseURL: playerPage)
        return view
    }

    func makeCoordinator() -> Coordinator { Coordinator(openURL: openURL) }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let openURL: OpenURLAction

        init(openURL: OpenURLAction) {
            self.openURL = openURL
        }

        /// The player can move around inside its frame. The page around it stays put.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.targetFrame?.isMainFrame == false { return .allow }
            if action.request.url == playerPage || action.request.url?.absoluteString == "about:blank" { return .allow }
            if action.navigationType == .linkActivated { open(action.request.url) }
            return .cancel
        }

        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for action: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            open(action.request.url)
            return nil
        }

        private func open(_ url: URL?) {
            guard let url, ["https", "http"].contains(url.scheme?.lowercased()) else { return }
            openURL(url)
        }
    }
}

#if os(macOS)
extension EmbeddedPlayerView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) { view.loadHTMLString("", baseURL: nil) }
}
#else
extension EmbeddedPlayerView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) { view.loadHTMLString("", baseURL: nil) }
}
#endif

// MARK: - Before it loads, and when it can't

/// Says what something is and where it's from, with a button to load it.
private struct MediaCard: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    let media: CanvasMedia
    let systemImage: String
    let action: String
    let detail: String
    let load: () -> Void

    var body: some View {
        // One above the other at the accessibility text sizes, where side by side splits words.
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        Button(action: load) {
            layout {
                if !isLarge { Image(systemName: systemImage).font(.title2).foregroundStyle(.tint).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(media.name ?? media.label).fontWeight(.medium).multilineTextAlignment(.leading)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                if !isLarge { Spacer(minLength: 0) }
                Text(action).fontWeight(.medium).foregroundStyle(.tint)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(idealWidth: 280, maxWidth: 640)
        .contextMenu { Button("Open in Browser", systemImage: "arrow.up.right.square") { openURL(media.link) } }
        .accessibilityLabel("\(action) \(media.label)")
        .accessibilityHint(detail)
    }
}

private struct MediaLink: View {
    let media: CanvasMedia
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Link(media.label, destination: media.link).multilineTextAlignment(.leading)
            Text("\(note) It opens in your browser instead.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
