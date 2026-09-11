//
//  TmdbExpandedSurface.swift
//  Tmdb
//
//  The full Cinema browser: a search bar over four catalogue rows stacked
//  top to bottom — Trending, Upcoming, Now Playing, Latest on Digital —
//  each with a Movies/Series scope and a horizontal poster row. Tapping a
//  poster pushes a detail page with backdrop, synopsis, cast, and crew.
//

import DroppyKit
import SwiftUI

// MARK: - Provider

extension TmdbDroplet: ExpandedSurfaceHosting {
    public var expandedSurfaceProvider: (any ExpandedSurfaceProviding)? { self }
}

extension TmdbDroplet: ExpandedSurfaceProviding {

    public var expandedSurfaces: [ExpandedSurfaceDescriptor] {
        [
            ExpandedSurfaceDescriptor(
                id: "browse",
                title: "Cinema",
                systemImage: "popcorn",
                suppresses: [.takeover]
            )
        ]
    }

    public func makeExpandedSurfaceView(_ id: ExpandedSurfaceID, context: ExpandedSurfaceContext) -> AnyView {
        guard id.rawValue == "browse" else { return AnyView(EmptyView()) }
        return AnyView(TmdbBrowseView(droplet: self, context: context))
    }

    public func expandedSurfaceSize(_ id: ExpandedSurfaceID, fitting proposal: ExpandedSurfaceSizeProposal) -> CGSize? {
        // A browser wants width for its poster rows and height for four
        // stacked sections, so take everything the host is willing to give.
        CGSize(width: proposal.maximumSize.width, height: proposal.maximumSize.height * 0.88)
    }
}

// MARK: - Browse

/// Search over four catalogue rows, each independently scopable to Movies
/// or Series.
private struct TmdbBrowseView: View {
    @ObservedObject var droplet: TmdbDroplet
    let context: ExpandedSurfaceContext
    @State private var states: [TmdbSection: TmdbSectionState] = [:]
    @State private var path = NavigationPath()
    @State private var searchText = ""
    @State private var searchKind: TMDBMediaKind = .movie
    @State private var searchResults: [TMDBItem] = []
    @State private var searchStatus: SearchStatus = .idle

    enum SearchStatus: Equatable {
        case idle
        case loading
        case done
        case failed(String)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: DroppySpacing.lg) {
                    header
                    searchBar
                    if searchText.isEmpty {
                        sections
                    } else {
                        searchBody
                    }
                }
                .padding(DroppySpacing.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible)
            .navigationDestination(for: TMDBItem.self) { item in
                TmdbDetailView(droplet: droplet, item: item)
            }
        }
        .tint(AdaptiveColors.notchSurfacePrimaryText)
        .onAppear { consumePendingDetail() }
        .onChange(of: droplet.pendingDetail) { _ in consumePendingDetail() }
        .clipShape(
            UnevenRoundedRectangle(
                bottomLeadingRadius: DroppyRadius.large,
                bottomTrailingRadius: DroppyRadius.large,
                style: .continuous
            )
        )
    }

    /// A shelf poster tap queues the title it was tapped on; pushing it onto
    /// the path opens its details without a second tap.
    private func consumePendingDetail() {
        guard let pending = droplet.pendingDetail else { return }
        droplet.pendingDetail = nil
        // Give the host's open spring a moment, then push.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            path.append(pending)
        }
    }

    private var header: some View {
        HStack(spacing: DroppySpacing.sm) {
            Image(systemName: "popcorn")
                .font(.system(size: 20, weight: .semibold))
            VStack(alignment: .leading, spacing: 1) {
                Text("Cinema")
                    .font(.system(size: 18, weight: .bold))
                Text("Trending · Upcoming · Now Playing · Latest on Digital")
                    .font(.system(size: 11))
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            }
            Spacer(minLength: 0)
            Text(droplet.region.flag)
                .font(.system(size: 16))
        }
        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: DroppySpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            TextField("Search movies or series", text: $searchText)
                .font(.system(size: 13))
                .textFieldStyle(.plain)
                .onSubmit { runSearch() }
            if !searchText.isEmpty {
                if searchStatus == .loading {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Button {
                        searchText = ""
                        searchStatus = .idle
                        searchResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                }
            }
        }
        .padding(.horizontal, DroppySpacing.md)
        .padding(.vertical, DroppySpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous)
                .fill(AdaptiveColors.notchSurfaceCardFill)
        )
        .onChange(of: searchText) { newValue in
            // Debounce: TMDB's search is fast, but per-keystroke is abuse.
            Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                if newValue == searchText, !newValue.isEmpty {
                    runSearch()
                }
            }
        }
    }

    private func runSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        guard droplet.client.isConfigured else {
            searchStatus = .failed("Add a TMDB key in Settings")
            return
        }
        let kind = searchKind
        searchStatus = .loading
        Task {
            do {
                let items = try await droplet.client.search(query, kind: kind)
                searchResults = items
                searchStatus = .done
            } catch {
                searchStatus = .failed((error as? TMDBError)?.errorDescription ?? "Could not reach TMDB")
            }
        }
    }

    @ViewBuilder
    private var searchBody: some View {
        HStack(spacing: DroppySpacing.md) {
            Text("Results for “\(searchText)”")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            Spacer(minLength: 0)
            kindToggle(kind: searchKind) { searchKind = $0; runSearch() }
        }
        switch searchStatus {
        case .failed(let message):
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        case .loading, .idle, .done:
            if searchResults.isEmpty {
                HStack(spacing: DroppySpacing.sm) {
                    Image(systemName: "magnifyingglass")
                    Text(searchStatus == .loading ? "Searching…" : "No matches. Check the Movies / Series toggle.")
                }
                .font(.system(size: 12))
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            } else {
                posterRow(searchResults)
            }
        }
    }

    // MARK: Sections

    private var sections: some View {
        ForEach(TmdbSection.allCases) { section in
            TmdbSectionBlock(
                section: section,
                state: states[section] ?? TmdbSectionState(),
                onChangeKind: { kind in
                    var s = states[section] ?? TmdbSectionState()
                    s.kind = kind
                    states[section] = s
                },
                onRetry: {
                    var s = states[section] ?? TmdbSectionState()
                    s.retryTick += 1
                    states[section] = s
                }
            )
            .task(id: loadID(for: section)) {
                await load(section: section)
            }
        }
    }

    private func loadID(for section: TmdbSection) -> String {
        let s = states[section] ?? TmdbSectionState()
        return "\(section.rawValue)-\(s.kind.rawValue)-\(s.retryTick)"
    }

    private func load(section: TmdbSection) async {
        var snapshot = states[section] ?? TmdbSectionState()
        let kind = snapshot.kind
        snapshot.isLoading = true
        snapshot.error = nil
        states[section] = snapshot

        guard droplet.client.isConfigured else {
            var s = states[section] ?? TmdbSectionState()
            s.isLoading = false
            s.error = "Add a TMDB key in Settings"
            states[section] = s
            return
        }

        do {
            let items = try await fetch(for: section, kind: kind)
            var s = states[section] ?? TmdbSectionState()
            s.items = items
            s.isLoading = false
            s.hasLoaded = true
            states[section] = s
        } catch {
            var s = states[section] ?? TmdbSectionState()
            s.isLoading = false
            s.error = (error as? TMDBError)?.errorDescription ?? "Could not reach TMDB"
            states[section] = s
        }
    }

    private func fetch(for section: TmdbSection, kind: TMDBMediaKind) async throws -> [TMDBItem] {
        switch section {
        case .trending:
            return try await droplet.client.trending(kind)
        case .upcoming:
            return try await droplet.client.upcoming(kind, region: droplet.region)
        case .nowPlaying:
            return try await droplet.client.nowPlaying(region: droplet.region)
        case .latestOnDigital:
            return try await droplet.client.latestDigital(kind, region: droplet.region)
        }
    }

    // MARK: Shared pieces

    private func posterRow(_ items: [TMDBItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: DroppySpacing.md) {
                ForEach(items) { item in
                    NavigationLink(value: item) {
                        TmdbPosterCard(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func kindToggle(kind: TMDBMediaKind, action: @escaping (TMDBMediaKind) -> Void) -> some View {
        HStack(spacing: 2) {
            ForEach(TMDBMediaKind.allCases) { k in
                Button { action(k) } label: {
                    Text(k.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(
                            kind == k ? AnyShapeStyle(AdaptiveColors.notchSurfacePrimaryText) : AnyShapeStyle(AdaptiveColors.notchSurfaceTertiaryText)
                        )
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(kind == k ? AnyShapeStyle(AdaptiveColors.notchSurfaceCardFill) : AnyShapeStyle(Color.clear))
                        )
                        .animation(.easeOut(duration: 0.15), value: kind)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }
}

/// Mutating per-section state held by the browse view. Every write goes
/// through the `@State` dictionary, which is what SwiftUI diffs.
private struct TmdbSectionState {
    var kind: TMDBMediaKind = .movie
    var items: [TMDBItem] = []
    var isLoading = false
    var error: String? = nil
    var hasLoaded = false
    var retryTick = 0
}

/// One of the four stacked catalogues.
private enum TmdbSection: String, CaseIterable, Identifiable {
    case trending = "Trending"
    case nowPlaying = "Now Playing"
    case upcoming = "Upcoming"
    case latestOnDigital = "Latest on Digital"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .trending: "What everyone is watching this week"
        case .upcoming: "Fresh out of the gate"
        case .nowPlaying: "In theatres near you"
        case .latestOnDigital: "Just landed on streaming and rental"
        }
    }

    var emptyText: String {
        switch self {
        case .trending: "Nothing trending right now"
        case .upcoming: "Nothing listed yet"
        case .nowPlaying: "No theatrical showings listed"
        case .latestOnDigital: "No fresh digital releases"
        }
    }
}

// MARK: - Section block

/// Title + Movies/Series toggle + one horizontal poster row.
private struct TmdbSectionBlock: View {
    let section: TmdbSection
    let state: TmdbSectionState
    let onChangeKind: (TMDBMediaKind) -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            HStack(alignment: .center, spacing: DroppySpacing.md) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(section.rawValue)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    Text(section.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                }
                Spacer(minLength: 0)
                TmdbKindToggle(kind: state.kind, action: onChangeKind)
            }
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if let error = state.error {
            HStack(spacing: DroppySpacing.sm) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(Color.orange)
                Text(error)
                    .font(.system(size: 12))
                Button("Retry", action: onRetry)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
        } else if state.items.isEmpty {
            HStack(spacing: DroppySpacing.sm) {
                Image(systemName: "popcorn")
                Text(state.isLoading ? "Loading…" : section.emptyText)
                    .font(.system(size: 12))
            }
            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: DroppySpacing.md) {
                    ForEach(state.items) { item in
                        NavigationLink(value: item) {
                            TmdbPosterCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// The Movies/Series capsule toggle, extracted so search and sections share it.
struct TmdbKindToggle: View {
    let kind: TMDBMediaKind
    let action: (TMDBMediaKind) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TMDBMediaKind.allCases) { k in
                Button { action(k) } label: {
                    Text(k.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(
                            kind == k ? AnyShapeStyle(AdaptiveColors.notchSurfacePrimaryText) : AnyShapeStyle(AdaptiveColors.notchSurfaceTertiaryText)
                        )
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(kind == k ? AnyShapeStyle(AdaptiveColors.notchSurfaceCardFill) : AnyShapeStyle(Color.clear))
                        )
                        .animation(.easeOut(duration: 0.15), value: kind)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }
}

// MARK: - Poster card

/// Poster + capped title + date line, laid out with fixed frames so every
/// card in a row is the same size regardless of title length.
private struct TmdbPosterCard: View {
    let item: TMDBItem

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
            ZStack(alignment: .bottomTrailing) {
                poster
                    .frame(width: 104, height: 156)
                    .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous))
                if item.rating > 0 {
                    ratingPill
                }
            }
            Text(item.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(2)
                .frame(width: 104, height: 30, alignment: .leading)
            HStack(spacing: 3) {
                if let year = item.year {
                    Text(year)
                }
                if !item.shortDate.isEmpty {
                    Text("· \(item.shortDate)")
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            .frame(width: 104, alignment: .leading)
        }
        .frame(width: 104, alignment: .leading)
    }

    private var ratingPill: some View {
        HStack(spacing: 2) {
            Image(systemName: "star.fill")
                .font(.system(size: 8))
            Text(String(format: "%.1f", item.rating))
                .font(.system(size: 9, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.black.opacity(0.65)))
        .padding(4)
    }

    private var poster: some View {
        AsyncImage(url: item.posterURL) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: .fill)
            default:
                ZStack {
                    AdaptiveColors.notchSurfaceCardFill
                    Image(systemName: "film")
                        .font(.system(size: 20))
                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                }
            }
        }
    }
}
