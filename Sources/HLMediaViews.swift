import AVFoundation
import AVKit
import SwiftUI

struct HLAmbientBackground: View {
    var backdropURL: URL? = nil

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.035, blue: 0.065)

            if let backdropURL {
                AsyncImage(url: backdropURL) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    }
                }
                .opacity(0.24)
                .blur(radius: 48)
                .animation(.easeInOut(duration: 0.5), value: backdropURL)
            }

            RadialGradient(
                colors: [Color.accentColor.opacity(0.22), .clear],
                center: .topLeading,
                startRadius: 40,
                endRadius: 900
            )

            LinearGradient(
                colors: [
                    .clear,
                    Color(red: 0.04, green: 0.035, blue: 0.07).opacity(0.86),
                    Color(red: 0.025, green: 0.025, blue: 0.045)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

struct HLPosterTile: View {
    let card: HLMediaCard

    private let width: CGFloat = 220
    private let height: CGFloat = 310

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                AsyncImage(url: card.posterURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        ZStack {
                            LinearGradient(
                                colors: [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "play.tv")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.25), .black.opacity(0.90)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(spacing: 6) {
                    if !card.category.isEmpty {
                        pill(card.category, color: Color.accentColor)
                    }
                    Spacer()
                    if card.statusCode == 1 {
                        pill("Emisión", color: Color.green.opacity(0.90))
                    }
                }
                .padding(12)

                if !card.startDate.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Text(String(card.startDate.prefix(4)))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                            Spacer()
                        }
                        .padding(12)
                    }
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }

            Text(card.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, height: 52, alignment: .topLeading)
                .foregroundStyle(.primary)
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
    }
}

struct HLHeroCard: View {
    let card: HLMediaCard

    private let width: CGFloat = 760
    private let height: CGFloat = 360

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: card.backdropURL ?? card.posterURL) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    LinearGradient(
                        colors: [Color.accentColor.opacity(0.25), Color.black],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .frame(width: width, height: height)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.55), .black.opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [.black.opacity(0.70), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(card.category.isEmpty ? "OVA" : card.category)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.accentColor, in: Capsule())

                    if !card.startDate.isEmpty {
                        Text(String(card.startDate.prefix(4)))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }

                    Text("HD · Sin anuncios")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.14), in: Capsule())
                }

                Text(card.title)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if !card.synopsis.isEmpty {
                    Text(card.synopsis)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(2)
                        .frame(maxWidth: 620, alignment: .leading)
                }
            }
            .padding(28)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        }
    }
}

struct HLEpisodeTile: View {
    let episode: HLEpisodeCard
    let watched: Bool

    private let width: CGFloat = 356
    private let height: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: episode.thumbnailURL ?? episode.posterURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        ZStack {
                            LinearGradient(
                                colors: [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "play.rectangle.fill")
                                .font(.title)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.25), .black.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack {
                    Label("Ep. \(episode.episodeNumber)", systemImage: "play.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.accentColor, in: Capsule())

                    Spacer()

                    if watched {
                        Label("Visto", systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.85), in: Capsule())
                    }
                }
                .padding(12)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }

            Text(episode.seriesTitle)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, height: 50, alignment: .topLeading)
                .foregroundStyle(.primary)
        }
    }
}

struct HLBusyOverlay: View {
    let message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.78)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                ProgressView()
                    .scaleEffect(1.4)
                Text(message)
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            .padding(42)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

struct HLNativePlayerController: UIViewControllerRepresentable {
    let stream: HLPlayableStream

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let options: [String: Any] = stream.headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let asset = AVURLAsset(url: stream.streamURL, options: options)
        let item = AVPlayerItem(asset: asset)

        let titleMeta = AVMutableMetadataItem()
        titleMeta.identifier = .commonIdentifierTitle
        titleMeta.value = stream.title as NSString
        let subMeta = AVMutableMetadataItem()
        subMeta.identifier = .commonIdentifierDescription
        subMeta.value = stream.subtitle as NSString
        item.externalMetadata = [titleMeta, subMeta]

        let player = AVPlayer(playerItem: item)
        controller.player = player
        controller.showsPlaybackControls = true
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: ()) {
        uiViewController.player?.pause()
        uiViewController.player = nil
    }
}

struct HLFullScreenPlayerView: View {
    let stream: HLPlayableStream

    var body: some View {
        HLNativePlayerController(stream: stream)
            .ignoresSafeArea()
    }
}
