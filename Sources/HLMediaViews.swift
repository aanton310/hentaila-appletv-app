import AVFoundation
import AVKit
import SwiftUI

struct HLPosterTile: View {
    let card: HLMediaCard

    private let width: CGFloat = 210
    private let height: CGFloat = 296

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                AsyncImage(url: card.posterURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        ZStack {
                            Color.white.opacity(0.08)
                            Image(systemName: "play.tv")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.84)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack {
                    if !card.category.isEmpty {
                        pill(card.category, color: Color.accentColor)
                    }
                    Spacer()
                    if card.statusCode == 1 {
                        pill("Emisión", color: .green.opacity(0.85))
                    }
                }
                .padding(10)

                if !card.startDate.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Text(String(card.startDate.prefix(4)))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                            Spacer()
                        }
                        .padding(10)
                    }
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(card.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
                .foregroundStyle(.primary)
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
    }
}

struct HLHeroCard: View {
    let card: HLMediaCard

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: card.backdropURL ?? card.posterURL) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    Color.white.opacity(0.08)
                }
            }
            .frame(width: 740, height: 340)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.92)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(card.category.isEmpty ? "OVA" : card.category)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor, in: Capsule())

                    if !card.startDate.isEmpty {
                        Text(String(card.startDate.prefix(4)))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                }

                Text(card.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if !card.synopsis.isEmpty {
                    Text(card.synopsis)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(2)
                }
            }
            .padding(26)
        }
        .frame(width: 740, height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct HLEpisodeTile: View {
    let episode: HLEpisodeCard
    let watched: Bool

    private let width: CGFloat = 330
    private let height: CGFloat = 186

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: episode.thumbnailURL ?? episode.posterURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        ZStack {
                            Color.white.opacity(0.08)
                            Image(systemName: "play.rectangle.fill")
                                .font(.title)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.85)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack {
                    Text("Episodio \(episode.episodeNumber)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor, in: Capsule())

                    Spacer()

                    if watched {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                .padding(12)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(episode.seriesTitle)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .frame(width: width, alignment: .leading)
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
