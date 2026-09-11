//
//  TmdbShelfWidget.swift
//  Tmdb
//
//  The shelf card: a poster wall of what's playing now. Tapping it (or the
//  Browse button) opens the full Cinema browser.
//

import DroppyKit
import SwiftUI

extension TmdbDroplet: ShelfWidgetProviding {
    public var widgetDescriptors: [ShelfWidgetDescriptor] {
        [
            ShelfWidgetDescriptor(
                id: "now-playing",
                title: "Cinema",
                systemImage: "popcorn",
                layoutTraits: ShelfWidgetLayoutTraits(
                    // Both widths are required. Droppy refuses a descriptor
                    // that leaves either one to a host fallback.
                    preferredSoloWidth: 440,
                    preferredPairedWidth: 220,
                    contentHeight: .fixed(150)
                ),
                searchKeywords: ["cinema", "tmdb", "movies", "now playing", "posters"]
            )
        ]
    }

    public func makeWidgetView(_ id: ShelfWidgetID, context: ShelfWidgetContext) -> AnyView {
        AnyView(TmdbShelfWidgetView(droplet: self, context: context))
    }

    public func makeWidgetSettingsPopover(_ id: ShelfWidgetID) -> AnyView? { nil }
}

/// The widget. Solo and paired are different compositions, not one view at
/// two widths — branch on `context.isCompact`, never on a width comparison.
///
/// Solo lays out as a poster wall: full-height posters with the title and
/// rating in a bar laid over each poster's bottom edge, so the art carries
/// the card instead of text underneath it.
private struct TmdbShelfWidgetView: View {
    @ObservedObject var droplet: TmdbDroplet
    let context: ShelfWidgetContext

    /// Poster geometry for the solo row. Five fit the 440pt canvas with
    /// padding; the 2:3 ratio is what movie posters are printed at.
    private static let posterWidth: CGFloat = 74
    private static let posterHeight: CGFloat = 111

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            header
            if context.isCompact {
                compactBody
            } else {
                fullBody
            }
            Spacer(minLength: 0)
        }
        .padding(DroppySpacing.mdl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: DroppySpacing.xsm) {
            Image(systemName: "popcorn")
                .font(.system(size: 11, weight: .semibold))
            Text(verbatim: "\(droplet.region.flag) Cinema — in theatres, trending and new")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            Button { droplet.presentBrowse() } label: {
                HStack(spacing: 3) {
                    Text("Browse")
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(AdaptiveColors.notchSurfaceCardFill))
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
    }

    // MARK: Solo — poster wall

    @ViewBuilder
    private var fullBody: some View {
        if let message = droplet.status.message {
            emptyState(message)
        } else if droplet.shelfMix.isEmpty {
            emptyState("Loading…")
        } else {
            HStack(alignment: .top, spacing: DroppySpacing.sm) {
                ForEach(droplet.shelfMix.prefix(5)) { entry in
                    Button { droplet.presentBrowse(detail: entry) } label: {
                        posterCard(entry)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: Self.posterHeight)
        }
    }

    /// One poster with its title and rating laid over the bottom edge.
    private func posterCard(_ entry: TMDBItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            posterImage(entry.posterURL)

            // The info bar: a solid dark fill, not a gradient — Droppy's
            // surfaces are flat, and a gradient here would read as a vignette.
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: entry.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .lineLimit(1)
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.yellow)
                    Text(verbatim: String(format: "%.1f", entry.rating))
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black.opacity(0.55))
        }
        .frame(width: Self.posterWidth, height: Self.posterHeight)
        .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.sm, style: .continuous))
    }

    // MARK: Paired — one poster, room for two lines

    @ViewBuilder
    private var compactBody: some View {
        if let message = droplet.status.message {
            emptyState(message)
        } else if let first = droplet.shelfMix.first {
            HStack(alignment: .center, spacing: DroppySpacing.sm) {
                posterImage(first.posterURL)
                    .frame(width: 50, height: 75)
                    .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.sm, style: .continuous))
                VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                    Text(verbatim: first.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                        .lineLimit(2)
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.yellow)
                        Text(verbatim: String(format: "%.1f", first.rating))
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                        if !first.shortDate.isEmpty {
                            Text(verbatim: "· \(first.shortDate)")
                                .font(.system(size: 10))
                                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { droplet.presentBrowse(detail: first) }
        } else {
            emptyState("Loading…")
        }
    }

    // MARK: Shared

    private func posterImage(_ url: URL?) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: .fill)
            default:
                ZStack {
                    AdaptiveColors.notchSurfaceCardFill
                    Image(systemName: "film")
                        .font(.system(size: 14))
                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                }
            }
        }
    }

    private func emptyState(_ message: String) -> some View {
        HStack(spacing: DroppySpacing.sm) {
            Image(systemName: "popcorn")
                .font(.system(size: 16))
            Text(verbatim: message)
                .font(.system(size: 12))
        }
        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        .frame(maxWidth: .infinity, minHeight: 60)
    }
}
