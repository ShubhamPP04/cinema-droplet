//
//  ShelfWidget.swift
//  Theatre
//
//  The shelf card: what is in theatres now, as a row of posters. Tapping
//  the card opens the browser on Now playing; tapping a poster opens that
//  film.
//

import DroppyKit
import SwiftUI

extension TheatreDroplet: ShelfWidgetCompositionProviding {
    public var widgetDescriptors: [ShelfWidgetDescriptor] {
        [
            ShelfWidgetDescriptor(
                id: "in-theatres",
                title: "Theatre",
                systemImage: "theatermasks",
                layoutTraits: ShelfWidgetLayoutTraits(
                    // Heights are the content's, header row included.
                    single: ShelfWidgetModeSize(width: 460, contentHeight: 196),
                    split: ShelfWidgetModeSize(width: 230, contentHeight: 124),
                    header: .standard
                ),
                searchKeywords: ["movies", "films", "cinema", "theatre", "now playing", "upcoming"]
            )
        ]
    }

    public func makeWidgetContent(_ id: ShelfWidgetID, layout: ShelfWidgetLayout) -> AnyView {
        AnyView(TheatreWidget(droplet: self))
    }

    public func makeWidgetSettingsPopover(_ id: ShelfWidgetID) -> AnyView? { nil }
}

private struct TheatreWidget: View {
    @ObservedObject var droplet: TheatreDroplet
    @Environment(\.dropletWidgetLayout) private var layout
    @Environment(\.dropletWidgetIsVisible) private var isVisible
    @State private var countedVisible = false

    private var feed: Feed { droplet.feed(.nowPlaying) }

    var body: some View {
        DropletWidgetComposition {
            ShelfWidgetScaffold("In theatres", systemImage: "theatermasks") {
                headerControls
            } content: {
                content { PosterRow(droplet: droplet, movies: feed.movies) }
            }
        } split: {
            ShelfWidgetScaffold("In theatres", systemImage: "theatermasks") {
                openButton
            } content: {
                content { LeadFilm(droplet: droplet, movies: feed.movies) }
            }
        }
        .onChange(of: isVisible && layout?.isPreview != true, initial: true) { _, visible in
            syncVisibility(visible)
        }
        .onDisappear { syncVisibility(false) }
    }

    private func syncVisibility(_ visible: Bool) {
        guard visible != countedVisible else { return }
        countedVisible = visible
        droplet.widgetVisibilityDidChange(visible)
    }

    // MARK: Header

    private var headerControls: some View {
        HStack(spacing: layout?.metrics.controlSpacing ?? DroppySpacing.sm) {
            Text(verbatim: droplet.country.flag)
                .help(droplet.country.name)
            Button("Upcoming", systemImage: "calendar") {
                droplet.presentBrowser(.upcoming)
            }
            .labelStyle(.iconOnly)
            .help("Upcoming in theatres")
            openButton
        }
    }

    private var openButton: some View {
        Button("Open Theatre", systemImage: "arrow.up.left.and.arrow.down.right") {
            droplet.presentBrowser(.nowPlaying)
        }
        .labelStyle(.iconOnly)
        .help("Open Theatre")
    }

    // MARK: Content

    /// The films, or why there are none.
    @ViewBuilder
    private func content<Films: View>(@ViewBuilder films: () -> Films) -> some View {
        if droplet.credential == nil {
            ShelfWidgetEmptyState(
                "Add a TMDB key",
                systemImage: "key",
                message: "Theatre uses your own free TMDB key.",
                action: .init("Set up", systemImage: "gearshape") { droplet.openSettings() }
            )
        } else if !feed.movies.isEmpty {
            films()
        } else if case .failed(let message) = feed.phase {
            ShelfWidgetEmptyState(
                "Couldn't load films",
                systemImage: "exclamationmark.triangle",
                message: message,
                action: .init("Try again", systemImage: "arrow.clockwise") { droplet.reload(.nowPlaying) }
            )
        } else if feed.phase == .loaded {
            ShelfWidgetEmptyState(
                "Nothing in theatres",
                systemImage: "theatermasks",
                message: "TMDB lists no films showing in \(droplet.country.name) right now."
            )
        } else {
            ShelfWidgetEmptyState("Finding films", systemImage: "popcorn", message: "In theatres in \(droplet.country.name)")
        }
    }
}

// MARK: - Alone: a row of posters

private struct PosterRow: View {
    @ObservedObject var droplet: TheatreDroplet
    let movies: [Movie]
    @Environment(\.dropletWidgetLayout) private var layout

    private static let columns = 5
    private static let spacing = DroppySpacing.sm
    /// Title and date under each poster.
    private static let captionHeight: CGFloat = 30

    var body: some View {
        GeometryReader { proxy in
            let width = (proxy.size.width - Self.spacing * CGFloat(Self.columns - 1)) / CGFloat(Self.columns)
            let posterHeight = max(1, min(width * 1.5, proxy.size.height - Self.captionHeight))
            let posterWidth = posterHeight / 1.5
            let overflow = movies.count > Self.columns
            let shown = movies.prefix(overflow ? Self.columns - 1 : Self.columns)

            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(shown) { movie in
                    Button { droplet.presentBrowser(.nowPlaying, movie: movie) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            PosterImage(url: movie.posterURL(width: 185))
                                .frame(width: posterWidth, height: posterHeight)
                            Text(verbatim: movie.title)
                                .droppyWidgetText(.secondary)
                                .lineLimit(1)
                            Text(verbatim: movie.ratingText)
                                .droppyWidgetText(.caption)
                                .monospacedDigit()
                                .foregroundStyle(layout?.tertiaryForeground ?? AdaptiveColors.notchSurfaceTertiaryText)
                        }
                        .frame(width: posterWidth, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(movie.title)
                }
                if overflow {
                    Button { droplet.presentBrowser(.nowPlaying) } label: {
                        MoreTile(count: movies.count - shown.count, size: CGSize(width: posterWidth, height: posterHeight))
                    }
                    .buttonStyle(.plain)
                    .help("Every film in theatres")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct MoreTile: View {
    let count: Int
    let size: CGSize

    var body: some View {
        VStack(spacing: DroppySpacing.xs) {
            Image(systemName: "square.grid.2x2")
                .droppyWidgetText(.title)
            Text(verbatim: "+\(count)")
                .droppyWidgetText(.title)
                .monospacedDigit()
            Text("in theatres")
                .droppyWidgetText(.caption)
        }
        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
        .frame(width: size.width, height: size.height)
        .background(
            RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous)
                .fill(AdaptiveColors.notchSurfaceCardFill)
        )
        .contentShape(Rectangle())
    }
}

// MARK: - In a row: the lead film

private struct LeadFilm: View {
    @ObservedObject var droplet: TheatreDroplet
    let movies: [Movie]
    @Environment(\.dropletWidgetLayout) private var layout

    var body: some View {
        if let lead = movies.first {
            Button { droplet.presentBrowser(.nowPlaying, movie: lead) } label: {
                GeometryReader { proxy in
                    HStack(alignment: .center, spacing: DroppySpacing.sm) {
                        PosterImage(url: lead.posterURL(width: 185))
                            .frame(width: proxy.size.height / 1.5, height: proxy.size.height)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: lead.title)
                                .droppyWidgetText(.title)
                                .lineLimit(2)
                            Text(verbatim: lead.ratingText)
                                .droppyWidgetText(.caption)
                                .monospacedDigit()
                                .foregroundStyle(layout?.secondaryForeground ?? AdaptiveColors.notchSurfaceSecondaryText)
                            if movies.count > 1 {
                                Text(verbatim: "+\(movies.count - 1) more")
                                    .droppyWidgetText(.caption)
                                    .foregroundStyle(layout?.tertiaryForeground ?? AdaptiveColors.notchSurfaceTertiaryText)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(lead.title)
        }
    }
}

// MARK: - Shared

/// A poster at 2:3, with a quiet placeholder while it loads.
struct PosterImage: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: nil)) { phase in
            if let image = phase.image {
                image.resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    AdaptiveColors.notchSurfaceCardFill
                    Image(systemName: "film")
                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous))
    }
}

extension Movie {
    /// "★ 7.4", or "New" for a film nobody has rated yet.
    var ratingText: String {
        rating > 0 ? "★ \(rating.formatted(.number.precision(.fractionLength(1))))" : "New"
    }

    /// "14 Mar", with the year when it is not this one, or "Coming soon"
    /// when the list has no local date for it.
    var releaseText: String {
        guard let releaseDate else { return "Coming soon" }
        let sameYear = Calendar.current.isDate(releaseDate, equalTo: Date(), toGranularity: .year)
        return sameYear
            ? releaseDate.formatted(.dateTime.day().month(.abbreviated))
            : releaseDate.formatted(.dateTime.day().month(.abbreviated).year())
    }
}
