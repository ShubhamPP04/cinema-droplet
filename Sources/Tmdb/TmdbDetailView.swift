//
//  TmdbDetailView.swift
//  Tmdb
//
//  Pushed from a poster card: hero image, tagline, synopsis, streaming
//  availability, facts, cast, crew, seasons with per-episode stills for
//  series, recommendations, and a trailer.
//

import DroppyKit
import SwiftUI

struct TmdbDetailView: View {
    @ObservedObject var droplet: TmdbDroplet
    let item: TMDBItem
    @State private var detail: TMDBDetail?
    @State private var loadError: String?
    @State private var isLoading = false
    @State private var seasons: [TMDBSeason] = []
    @State private var selectedSeason: Int?
    @State private var selectedEpisodes: [TMDBEpisode] = []
    @State private var seasonLoadFailed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if let loadError {
                VStack(spacing: DroppySpacing.sm) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 20))
                    Text(loadError)
                        .font(.system(size: 13))
                    Button("Retry") { Task { await load(forced: true) } }
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            } else if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await load(forced: false) }
    }

    private func load(forced: Bool) async {
        if isLoading && !forced { return }
        isLoading = true
        loadError = nil
        do {
            let d = try await droplet.client.detail(id: item.id, kind: item.kind, region: droplet.region)
            detail = d
            if item.kind == .tv, let count = d.seasonCount, count > 0 {
                // Build lightweight season summaries from the detail itself;
                // episodes load lazily per season on selection.
                var built: [TMDBSeason] = []
                for n in 1...min(count, 50) {
                    built.append(TMDBSeason(
                        id: n,
                        number: n,
                        name: n == 0 ? "Specials" : "Season \(n)",
                        episodeCount: 0,
                        airDate: d.releaseDate,
                        overview: "",
                        episodes: []
                    ))
                }
                seasons = built
                selectedSeason = built.first?.number
                if let first = built.first {
                    await loadEpisodes(showID: item.id, season: first)
                }
            }
        } catch {
            loadError = (error as? TMDBError)?.errorDescription ?? "Could not reach TMDB"
        }
        isLoading = false
    }

    private func loadEpisodes(showID: Int, season: TMDBSeason) async {
        guard !seasonLoadFailed else { return }
        if let loaded = seasonCache[season.number] {
            selectedEpisodes = loaded
            return
        }
        do {
            let full = try await droplet.client.season(showID: showID, number: season.number)
            seasonCache[season.number] = full.episodes
            if selectedSeason == season.number {
                selectedEpisodes = full.episodes
            }
        } catch {
            seasonLoadFailed = true
        }
    }

    @State private var seasonCache: [Int: [TMDBEpisode]] = [:]

    private func content(_ detail: TMDBDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DroppySpacing.lg) {
                hero(detail)
                if let tagline = detail.tagline, !tagline.isEmpty {
                    Text(tagline)
                        .font(.system(size: 13, weight: .semibold))
                        .italic()
                        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                }
                actionsRow(detail)
                ratingBar(detail)
                if !detail.watchProviders.isEmpty {
                    providersSection(detail)
                }
                Text("Overview")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                Text(detail.overview.isEmpty ? "No synopsis yet." : detail.overview)
                    .font(.system(size: 13))
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    .lineSpacing(2)
                factsSection(detail)
                if item.kind == .tv && !seasons.isEmpty {
                    seasonsSection(detail)
                }
                if !detail.cast.isEmpty {
                    peopleSection(title: "Cast", people: detail.cast) { $0.role }
                }
                if !detail.crew.isEmpty {
                    peopleSection(title: "Crew", people: detail.crew) { $0.role }
                }
                if !detail.recommendations.isEmpty {
                    recommendationsSection(detail)
                }
                linksRow(detail)
            }
            .padding(DroppySpacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.black.opacity(0.25))
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: DroppySpacing.sm) {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Back")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(AdaptiveColors.notchSurfaceCardFill))
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                Text(item.kind.singular)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
            }
            .padding(.horizontal, DroppySpacing.xl)
            .padding(.vertical, DroppySpacing.sm)
            .background(Color.black.opacity(0.45))
        }
    }

    // MARK: Hero

    private func hero(_ detail: TMDBDetail) -> some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: detail.backdropURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: .fill)
                default:
                    ZStack {
                        AdaptiveColors.notchSurfaceCardFill
                        Image(systemName: "popcorn")
                            .font(.system(size: 28))
                            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                    }
                }
            }
            .frame(height: 170)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.large, style: .continuous))

            HStack(alignment: .bottom, spacing: DroppySpacing.md) {
                AsyncImage(url: detail.posterURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: .fill)
                    default:
                        ZStack {
                            AdaptiveColors.notchSurfaceCardFill
                            Image(systemName: "film")
                                .font(.system(size: 22))
                                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                        }
                    }
                }
                .frame(width: 92, height: 138)
                .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(detail.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        if let year = detail.year {
                            Text(year)
                        }
                        if let length = detail.lengthLine {
                            Text("· \(length)")
                        }
                        if let status = detail.status, !status.isEmpty {
                            Text("· \(status)")
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)

                    if !detail.genres.isEmpty {
                        Text(detail.genres.joined(separator: " · "))
                            .font(.system(size: 11))
                            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(DroppySpacing.sm)
        }
        .padding(.bottom, DroppySpacing.xs)
    }

    // MARK: Actions

    private func actionsRow(_ detail: TMDBDetail) -> some View {
        HStack(spacing: DroppySpacing.sm) {
            if let key = detail.trailerKey {
                Link(destination: URL(string: "https://www.youtube.com/watch?v=\(key)")!) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10))
                        Text("Trailer")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.red.opacity(0.75)))
                }
            }
            if let homepage = detail.homepageURL {
                linkLabel(title: "Website", icon: "safari", destination: homepage)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Rating bar

    private func ratingBar(_ detail: TMDBDetail) -> some View {
        HStack(spacing: DroppySpacing.md) {
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.yellow)
                Text(String(format: "%.1f", detail.rating))
                    .font(.system(size: 18, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(Color.yellow)
                        .frame(width: geo.size.width * detail.rating / 10)
                }
            }
            .frame(height: 6)
            Text(detail.voteCount > 0 ? "\(detail.voteCount) ratings" : "No ratings yet")
                .font(.system(size: 10))
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        }
    }

    // MARK: Providers

    private func providersSection(_ detail: TMDBDetail) -> some View {
        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
            Label("Where to watch in \(droplet.region.name)", systemImage: "play.tv")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DroppySpacing.xs) {
                    ForEach(detail.watchProviders, id: \.self) { name in
                        Text(name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(AdaptiveColors.notchSurfaceCardFill))
                    }
                }
            }
        }
    }

    // MARK: Facts

    private func factsSection(_ detail: TMDBDetail) -> some View {
        let facts: [(String, String)] = [
            (!detail.studios.isEmpty ? "Studios" : "", detail.studios.joined(separator: " · ")),
            (!detail.languages.isEmpty ? "Languages" : "", detail.languages.joined(separator: ", ")),
            (detail.seasonCount != nil ? "Seasons" : "", detail.seasonCount.map(String.init) ?? ""),
            (detail.status != nil && !detail.status!.isEmpty ? "Status" : "", detail.status ?? "")
        ].filter { !$0.1.isEmpty && !$0.0.isEmpty }
        return Group {
            if !facts.isEmpty {
                VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                    ForEach(facts, id: \.0) { label, value in
                        HStack(alignment: .firstTextBaseline, spacing: DroppySpacing.md) {
                            Text(label)
                                .font(.system(size: 11))
                                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                .frame(width: 80, alignment: .leading)
                            Text(value)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                        }
                    }
                }
                .padding(DroppySpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous)
                        .fill(AdaptiveColors.notchSurfaceCardFill.opacity(0.5))
                )
            }
        }
    }

    // MARK: Seasons & episodes

    private func seasonsSection(_ detail: TMDBDetail) -> some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            Text("Seasons & episodes")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DroppySpacing.xs) {
                    ForEach(seasons) { season in
                        Button {
                            selectedSeason = season.number
                            seasonLoadFailed = false
                            Task { await loadEpisodes(showID: item.id, season: season) }
                        } label: {
                            Text(season.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(
                                    selectedSeason == season.number
                                        ? AnyShapeStyle(AdaptiveColors.notchSurfacePrimaryText)
                                        : AnyShapeStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                )
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(
                                        selectedSeason == season.number
                                            ? AnyShapeStyle(AdaptiveColors.notchSurfaceCardFill)
                                            : AnyShapeStyle(Color.white.opacity(0.06))
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if seasonLoadFailed {
                Text("Episodes unavailable for this season")
                    .font(.system(size: 11))
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            } else if selectedEpisodes.isEmpty {
                HStack(spacing: DroppySpacing.xs) {
                    ProgressView().controlSize(.mini)
                    Text("Loading episodes…")
                        .font(.system(size: 11))
                }
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            } else {
                VStack(spacing: DroppySpacing.sm) {
                    ForEach(selectedEpisodes) { ep in
                        HStack(alignment: .top, spacing: DroppySpacing.md) {
                            Text(String(format: "E%02d", ep.number))
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                .frame(width: 34, alignment: .trailing)
                            AsyncImage(url: ep.stillURL) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().aspectRatio(contentMode: .fill)
                                default:
                                    AdaptiveColors.notchSurfaceCardFill
                                }
                            }
                            .frame(width: 96, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.small, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ep.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    if !ep.shortDate.isEmpty {
                                        Text(ep.shortDate)
                                    }
                                    if ep.rating > 0 {
                                        Text(String(format: "★ %.1f", ep.rating))
                                    }
                                }
                                .font(.system(size: 10))
                                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                Text(ep.overview)
                                    .font(.system(size: 10))
                                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(DroppySpacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                        )
                    }
                }
            }
        }
    }

    // MARK: People

    private func peopleSection(title: String, people: [TMDBPerson], role: @escaping (TMDBPerson) -> String) -> some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: DroppySpacing.md) {
                    ForEach(people) { person in
                        VStack(spacing: 4) {
                            AsyncImage(url: person.profileURL) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().aspectRatio(contentMode: .fill)
                                default:
                                    ZStack {
                                        AdaptiveColors.notchSurfaceCardFill
                                        Image(systemName: "person.fill")
                                            .font(.system(size: 18))
                                            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                    }
                                }
                            }
                            .frame(width: 64, height: 64)
                            .clipShape(Circle())

                            Text(person.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                .lineLimit(1)
                                .frame(width: 76)
                            Text(role(person))
                                .font(.system(size: 10))
                                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                .lineLimit(1)
                                .frame(width: 76)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: Recommendations

    private func recommendationsSection(_ detail: TMDBDetail) -> some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            Text("More like this")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: DroppySpacing.md) {
                    ForEach(detail.recommendations) { rec in
                        NavigationLink(value: rec) {
                            VStack(alignment: .leading, spacing: 4) {
                                AsyncImage(url: rec.posterURL) { phase in
                                    switch phase {
                                    case .success(let image):
                                        image.resizable().aspectRatio(contentMode: .fill)
                                    default:
                                        AdaptiveColors.notchSurfaceCardFill
                                    }
                                }
                                .frame(width: 82, height: 123)
                                .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.small, style: .continuous))
                                Text(rec.title)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                    .lineLimit(1)
                                    .frame(width: 82, alignment: .leading)
                                if let year = rec.year {
                                    Text(year)
                                        .font(.system(size: 10))
                                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                        .frame(width: 82, alignment: .leading)
                                }
                            }
                            .frame(width: 82, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: Links

    private func linksRow(_ detail: TMDBDetail) -> some View {
        HStack(spacing: DroppySpacing.sm) {
            linkLabel(title: "TMDB page", icon: "arrow.up.right", destination: detail.detailURL)
        }
    }

    private func linkLabel(title: String, icon: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(AdaptiveColors.notchSurfaceCardFill))
        }
    }
}
