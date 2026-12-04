//
//  Browser.swift
//  Theatre
//
//  The browser on the expanded shelf: two tabs, Now playing and Upcoming,
//  each a grid of what that country's theatres show, and a film's page when
//  a poster is tapped.
//

import DroppyKit
import SwiftUI

extension TheatreDroplet: ExpandedSurfaceHosting {
    public var expandedSurfaceProvider: (any ExpandedSurfaceProviding)? { self }
}

extension TheatreDroplet: ExpandedSurfaceProviding {
    public var expandedSurfaces: [ExpandedSurfaceDescriptor] {
        [
            ExpandedSurfaceDescriptor(
                id: Self.browserID,
                title: "Theatre",
                systemImage: "theatermasks",
                // Room for the grid, and no closing while the pointer rests
                // on a poster. A click outside still closes it.
                suppresses: [.shelfWidgets, .autoCollapse],
                header: .standard
            )
        ]
    }

    public func makeExpandedSurfaceView(_ id: ExpandedSurfaceID, context: ExpandedSurfaceContext) -> AnyView {
        guard id == Self.browserID else { return AnyView(EmptyView()) }
        return AnyView(
            ExpandedSurfaceBox(context: context) {
                TheatreBrowser(droplet: self, isPreview: context.isPreview)
            }
        )
    }

    public func expandedSurfaceSize(_ id: ExpandedSurfaceID, fitting proposal: ExpandedSurfaceSizeProposal) -> CGSize? {
        CGSize(
            width: min(proposal.maximumSize.width, 720),
            height: min(proposal.maximumSize.height, 520)
        )
    }

    public func expandedSurfaceDidDismiss(
        _ id: ExpandedSurfaceID,
        presentation: ExpandedSurfacePresentation,
        reason: ExpandedSurfaceDismissalReason
    ) {
        browserDidDismiss()
    }
}

/// The one accent: the selected tab and the film's main action.
private let theatreRed = Color(red: 0.93, green: 0.30, blue: 0.27)

private struct TheatreBrowser: View {
    @ObservedObject var droplet: TheatreDroplet
    let isPreview: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let page = droplet.path.last {
                ShelfWidgetHeader(page.title, systemImage: page.systemImage) {
                    Button("Back", systemImage: "chevron.left") { droplet.back() }
                        .labelStyle(.iconOnly)
                        .help(backHelp)
                    closeButton
                }
                switch page {
                case .movie(let movie):
                    MovieDetailView(droplet: droplet, movie: movie)
                        .id(page)
                case .person(let member):
                    PersonDetailView(droplet: droplet, member: member)
                        .id(page)
                }
            } else {
                ShelfWidgetHeader("Theatre", systemImage: "theatermasks") {
                    Text(verbatim: "\(droplet.country.flag) \(droplet.country.name)")
                        .droppyWidgetText(.secondary)
                        .lineLimit(1)
                    closeButton
                }
                tabs
                    .padding(.vertical, DroppySpacing.sm)
                MovieGrid(droplet: droplet, showing: droplet.tab)
            }
        }
        .onAppear { if !isPreview { droplet.browserVisibilityDidChange(true) } }
        .onDisappear { if !isPreview { droplet.browserVisibilityDidChange(false) } }
    }

    private var closeButton: some View {
        Button("Close", systemImage: "xmark") { droplet.dismissBrowser() }
            .labelStyle(.iconOnly)
            .help("Close Theatre")
    }

    /// Where Back goes: the page under this one, or the tab.
    private var backHelp: String {
        let path = droplet.path
        guard path.count > 1 else { return "Back to \(droplet.tab.title.lowercased())" }
        return "Back to \(path[path.count - 2].title)"
    }

    private var tabs: some View {
        HStack(spacing: DroppySpacing.sm) {
            ForEach(Showing.allCases) { showing in
                let selected = droplet.tab == showing
                Button {
                    droplet.select(showing)
                } label: {
                    Label(tabTitle(showing), systemImage: showing.systemImage)
                }
                .buttonStyle(DroppyWashButtonStyle(tone: selected ? .accent(theatreRed) : .neutral, size: DroppyWashSize.header))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
            if droplet.sellsTicketsHere {
                if let city = droplet.city {
                    Button("Cinemas", systemImage: "building.2") {
                        droplet.open(BookingLinks.cinemas(in: city))
                    }
                    .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.header))
                    .help("Every cinema in \(city.name), on District")
                } else {
                    Button("Set city", systemImage: "building.2") { droplet.openSettings() }
                        .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.header))
                        .help("Pick a city in Theatre's settings to book on District and BookMyShow")
                }
            }
        }
    }

    /// "Now playing 24" once the list has loaded.
    private func tabTitle(_ showing: Showing) -> String {
        let feed = droplet.feed(showing)
        guard feed.phase != .idle, !feed.movies.isEmpty else { return showing.title }
        return "\(showing.title) \(feed.movies.count)\(feed.canLoadMore ? "+" : "")"
    }
}

// MARK: - Grid

private struct MovieGrid: View {
    @ObservedObject var droplet: TheatreDroplet
    let showing: Showing

    private var feed: Feed { droplet.feed(showing) }

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 136), spacing: DroppySpacing.md, alignment: .top)]

    var body: some View {
        if droplet.credential == nil {
            ShelfWidgetEmptyState(
                "Add a TMDB key",
                systemImage: "key",
                message: "Theatre uses your own free TMDB key.",
                action: .init("Set up", systemImage: "gearshape") { droplet.openSettings() }
            )
        } else if feed.movies.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: DroppySpacing.lg) {
                    ForEach(feed.movies) { movie in
                        Button { droplet.push(.movie(movie)) } label: {
                            PosterCard(movie: movie, caption: showing == .upcoming ? movie.releaseText : movie.ratingText)
                        }
                        .buttonStyle(.plain)
                        .help(movie.title)
                        .onAppear {
                            if movie.id == feed.movies.last?.id { droplet.loadMore(showing) }
                        }
                    }
                }
                footer
                    .padding(.vertical, DroppySpacing.md)
            }
            .scrollIndicators(.never)
            .droppyScrollEdgeFade(.vertical)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        switch feed.phase {
        case .failed(let message):
            ShelfWidgetEmptyState(
                "Couldn't load films",
                systemImage: "exclamationmark.triangle",
                message: message,
                action: .init("Try again", systemImage: "arrow.clockwise") { droplet.reload(showing) }
            )
        case .loaded:
            ShelfWidgetEmptyState(
                showing == .nowPlaying ? "Nothing in theatres" : "Nothing announced",
                systemImage: "theatermasks",
                message: "TMDB lists no films for \(droplet.country.name) here yet."
            )
        case .idle, .loading:
            ShelfWidgetEmptyState("Finding films", systemImage: showing.systemImage, message: "\(showing.title) in \(droplet.country.name)")
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch feed.phase {
        case .loading:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity)
        case .failed(let message):
            HStack(spacing: DroppySpacing.sm) {
                Text(verbatim: message)
                    .droppyWidgetText(.caption)
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                Button("Try again", systemImage: "arrow.clockwise") { droplet.loadMore(showing) }
            }
            .frame(maxWidth: .infinity)
        case .idle, .loaded:
            EmptyView()
        }
    }
}

private struct PosterCard: View {
    let movie: Movie
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
            PosterImage(url: movie.posterURL(width: 342))
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
            Text(verbatim: movie.title)
                .droppyWidgetText(.body)
                .lineLimit(1)
            Text(verbatim: caption)
                .droppyWidgetText(.caption)
                .monospacedDigit()
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - A film

private struct MovieDetailView: View {
    @ObservedObject var droplet: TheatreDroplet
    let movie: Movie

    @State private var detail: MovieDetail?
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DroppySpacing.lg) {
                HStack(alignment: .top, spacing: DroppySpacing.lg) {
                    PosterImage(url: detail?.posterURL ?? movie.posterURL(width: 342))
                        .frame(width: 140, height: 210)
                    VStack(alignment: .leading, spacing: DroppySpacing.sm) {
                        if let tagline = detail?.tagline {
                            Text(verbatim: tagline)
                                .droppyWidgetText(.secondary)
                                .italic()
                                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                        }
                        facts
                        actions
                        if droplet.sellsTicketsHere {
                            BookingRow(droplet: droplet, detail: detail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let detail {
                    if !detail.overview.isEmpty {
                        Text(verbatim: detail.overview)
                            .droppyWidgetText(.body)
                            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !detail.cast.isEmpty {
                        CastRow(droplet: droplet, cast: detail.cast)
                    }
                    Text("Film data from TMDB.")
                        .droppyWidgetText(.caption)
                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                } else if let failure {
                    HStack(spacing: DroppySpacing.sm) {
                        Text(verbatim: failure)
                            .droppyWidgetText(.secondary)
                            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                        Button("Try again", systemImage: "arrow.clockwise") { Task { await load() } }
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.top, DroppySpacing.sm)
            .padding(.bottom, DroppySpacing.lg)
        }
        .scrollIndicators(.never)
        .droppyScrollEdgeFade(.vertical)
        .task { await load() }
    }

    private func load() async {
        failure = nil
        do {
            detail = try await droplet.detail(for: movie)
        } catch is CancellationError {
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't reach TMDB"
        }
    }

    /// The properties table: release, length, certificate, rating, genres,
    /// director.
    private var facts: some View {
        Grid(alignment: .leading, horizontalSpacing: DroppySpacing.md, verticalSpacing: DroppySpacing.xs) {
            factRow("In theatres", value: releaseLine)
            if let runtime = detail?.runtimeText { factRow("Length", value: runtime) }
            if let certification = detail?.certification { factRow("Rated", value: certification) }
            factRow("Score", value: scoreLine)
            if let genres = detail?.genres, !genres.isEmpty {
                factRow("Genre", value: genres.prefix(3).joined(separator: ", "))
            }
            if let directors = detail?.directors, !directors.isEmpty {
                factRow(directors.count > 1 ? "Directors" : "Director", value: directors.joined(separator: ", "))
            }
        }
    }

    private func factRow(_ label: String, value: String) -> some View {
        GridRow {
            Text(label)
                .droppyWidgetText(.secondary)
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            Text(verbatim: value)
                .droppyWidgetText(.secondary)
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(2)
        }
    }

    private var releaseLine: String {
        let date = detail?.releaseDate ?? movie.releaseDate
        guard let date else { return "Date to come" }
        let text = date.formatted(.dateTime.day().month(.wide).year())
        return date > Date() ? "From \(text)" : "Since \(text)"
    }

    private var scoreLine: String {
        let rating = detail?.rating ?? movie.rating
        guard rating > 0 else { return "Not rated yet" }
        let score = rating.formatted(.number.precision(.fractionLength(1)))
        guard let votes = detail?.voteCount, votes > 0 else { return "★ \(score)" }
        return "★ \(score) from \(votes.formatted()) votes"
    }

    private var actions: some View {
        HStack(spacing: DroppySpacing.sm) {
            if let trailer = detail?.trailerURL {
                Button("Trailer", systemImage: "play.fill") { droplet.open(trailer) }
                    .buttonStyle(DroppyWashButtonStyle(tone: .accent(theatreRed), size: DroppyWashSize.header))
            }
            Button("TMDB", systemImage: "arrow.up.right") {
                droplet.open(detail?.pageURL ?? URL(string: "https://www.themoviedb.org/movie/\(movie.id)")!)
            }
            .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.header))
            .help("Open on themoviedb.org")
        }
        .padding(.top, DroppySpacing.xs)
    }
}

/// Where to book a film: District and BookMyShow for the user's city, with a
/// line saying what each button opens.
private struct BookingRow: View {
    @ObservedObject var droplet: TheatreDroplet
    let detail: MovieDetail?

    @State private var links: BookingLinks?

    var body: some View {
        if let city = droplet.city {
            VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                HStack(spacing: DroppySpacing.sm) {
                    Button("District", systemImage: "ticket.fill") {
                        droplet.open(links?.district ?? BookingLinks.city(city))
                    }
                    .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.header))
                    Button("BookMyShow", systemImage: "ticket") {
                        droplet.open(links?.bookMyShow ?? BookingLinks.bookMyShow(city))
                    }
                    .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.header))
                }
                Text(verbatim: caption(city))
                    .droppyWidgetText(.caption)
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .task(id: BookingKey(film: detail?.id, city: city)) {
                links = nil
                guard let detail else { return }
                links = await droplet.bookingLinks(for: detail, in: city)
            }
        } else {
            Button("Choose your city to book", systemImage: "building.2") { droplet.openSettings() }
                .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.header))
                .help("Pick a city in Theatre's settings")
        }
    }

    private struct BookingKey: Hashable {
        let film: Int?
        let city: City
    }

    private func caption(_ city: City) -> String {
        guard let links else { return "Looking for this film on District in \(city.name)…" }
        return links.districtIsExact
            ? "District opens this film in \(city.name). BookMyShow opens \(city.name)'s films."
            : "Both open \(city.name)'s films: District has no single page for this title there."
    }
}

private struct CastRow: View {
    @ObservedObject var droplet: TheatreDroplet
    let cast: [CastMember]

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            Text("Cast")
                .droppyWidgetText(.header)
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: DroppySpacing.md) {
                    ForEach(cast) { member in
                        Button { droplet.push(.person(member)) } label: {
                            VStack(spacing: DroppySpacing.xs) {
                                ProfileImage(url: member.profileURL)
                                    .frame(width: 56, height: 56)
                                    .clipShape(Circle())
                                Text(verbatim: member.name)
                                    .droppyWidgetText(.caption)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                Text(verbatim: member.character)
                                    .droppyWidgetText(.caption)
                                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                    .lineLimit(1)
                            }
                            .frame(width: 72)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("\(member.name)'s films")
                    }
                }
            }
            .scrollIndicators(.never)
            .droppyScrollEdgeFade(.horizontal)
        }
    }
}

/// A person's photo, with a quiet placeholder while it loads.
private struct ProfileImage: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: nil)) { phase in
            if let image = phase.image {
                image.resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    AdaptiveColors.notchSurfaceCardFill
                    Image(systemName: "person.fill")
                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                }
            }
        }
    }
}

// MARK: - A person

private struct PersonDetailView: View {
    @ObservedObject var droplet: TheatreDroplet
    let member: CastMember

    @State private var person: PersonDetail?
    @State private var failure: String?
    @State private var showsFullBiography = false

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 124), spacing: DroppySpacing.md, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DroppySpacing.lg) {
                HStack(alignment: .top, spacing: DroppySpacing.lg) {
                    ProfileImage(url: person?.profileURL ?? member.profileURL)
                        .frame(width: 140, height: 210)
                        .clipShape(RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous))
                    VStack(alignment: .leading, spacing: DroppySpacing.sm) {
                        facts
                        Button("TMDB", systemImage: "arrow.up.right") {
                            droplet.open(person?.pageURL ?? URL(string: "https://www.themoviedb.org/person/\(member.id)")!)
                        }
                        .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.header))
                        .help("Open on themoviedb.org")
                        .padding(.top, DroppySpacing.xs)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let person {
                    if !person.biography.isEmpty {
                        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                            Text(verbatim: person.biography)
                                .droppyWidgetText(.body)
                                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                                .lineLimit(showsFullBiography ? nil : 5)
                                .fixedSize(horizontal: false, vertical: true)
                            // Five lines hold about 400 characters at this width.
                            if person.biography.count > 400 {
                                Button(showsFullBiography ? "Less" : "More") { showsFullBiography.toggle() }
                                    .buttonStyle(DroppyWashButtonStyle(size: DroppyWashSize.row))
                            }
                        }
                    }
                    films(person.films)
                } else if let failure {
                    HStack(spacing: DroppySpacing.sm) {
                        Text(verbatim: failure)
                            .droppyWidgetText(.secondary)
                            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                        Button("Try again", systemImage: "arrow.clockwise") { Task { await load() } }
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.top, DroppySpacing.sm)
            .padding(.bottom, DroppySpacing.lg)
        }
        .scrollIndicators(.never)
        .droppyScrollEdgeFade(.vertical)
        .task { await load() }
    }

    private func load() async {
        failure = nil
        do {
            person = try await droplet.person(for: member)
        } catch is CancellationError {
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't reach TMDB"
        }
    }

    private var facts: some View {
        Grid(alignment: .leading, horizontalSpacing: DroppySpacing.md, verticalSpacing: DroppySpacing.xs) {
            if !member.character.isEmpty { factRow("Plays", value: member.character) }
            if let knownFor = person?.knownFor { factRow("Known for", value: knownFor) }
            if let birthday = person?.birthday {
                factRow("Born", value: bornLine(birthday))
            }
            if let deathday = person?.deathday {
                factRow("Died", value: deathday.formatted(.dateTime.day().month(.wide).year()))
            }
            if let place = person?.placeOfBirth { factRow("From", value: place) }
            if let films = person?.films, !films.isEmpty { factRow("Films", value: films.count.formatted()) }
        }
    }

    /// "12 March 1980 (46)", the age left out once they have died.
    private func bornLine(_ birthday: Date) -> String {
        let date = birthday.formatted(.dateTime.day().month(.wide).year())
        guard person?.deathday == nil,
              let age = Calendar.current.dateComponents([.year], from: birthday, to: Date()).year else { return date }
        return "\(date) (\(age))"
    }

    private func factRow(_ label: String, value: String) -> some View {
        GridRow {
            Text(label)
                .droppyWidgetText(.secondary)
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            Text(verbatim: value)
                .droppyWidgetText(.secondary)
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private func films(_ films: [Credit]) -> some View {
        if !films.isEmpty {
            VStack(alignment: .leading, spacing: DroppySpacing.sm) {
                Text("Films")
                    .droppyWidgetText(.header)
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                LazyVGrid(columns: columns, alignment: .leading, spacing: DroppySpacing.lg) {
                    ForEach(films) { credit in
                        Button { droplet.push(.movie(credit.movie)) } label: {
                            PosterCard(movie: credit.movie, caption: caption(for: credit))
                        }
                        .buttonStyle(.plain)
                        .help(credit.movie.title)
                    }
                }
            }
        }
    }

    /// "2024 · Paul Atreides", or "Coming soon · Director".
    private func caption(for credit: Credit) -> String {
        let year = credit.movie.releaseDate.map { $0.formatted(.dateTime.year()) } ?? "Coming soon"
        return credit.role.isEmpty ? year : "\(year) · \(credit.role)"
    }
}
