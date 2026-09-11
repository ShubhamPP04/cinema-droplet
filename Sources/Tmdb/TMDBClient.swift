//
//  TMDBClient.swift
//  Tmdb
//
//  A thin client over The Movie Database's v3 REST API. Owns nothing about
//  presentation — it returns normalised items, and every surface renders
//  them its own way.
//

import Foundation

// MARK: - Credential

/// A TMDB credential, either shape TMDB issues.
///
/// A v3 API key is a 32-character hex string sent as a query parameter. A v4
/// read access token is a long JWT-like string (has dots) sent as a bearer
/// header. Detecting which one the user pasted means the settings pane can
/// stay a single field instead of asking which kind they have.
struct TMDBCredential: Equatable {
    enum Kind: Equatable {
        case v3Key
        case v4Token
    }

    let raw: String
    let kind: Kind

    init?(raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        self.raw = trimmed
        self.kind = trimmed.contains(".") ? .v4Token : .v3Key
    }
}

// MARK: - Region

/// A country whose theatrical calendar TMDB can filter to.
///
/// Deliberately a short curated list rather than every ISO code: the picker
/// is one row in the settings pane, not a country database.
struct TMDBRegion: Hashable, Identifiable, Sendable {
    let code: String
    let name: String

    var id: String { code }

    /// The flag, built from the two letters as regional indicator symbols.
    var flag: String {
        code.uppercased().unicodeScalars.reduce(into: "") { result, scalar in
            guard let indicator = UnicodeScalar(127_397 + scalar.value) else { return }
            result.unicodeScalars.append(indicator)
        }
    }

    static let all: [TMDBRegion] = [
        TMDBRegion(code: "US", name: "United States"),
        TMDBRegion(code: "IN", name: "India"),
        TMDBRegion(code: "GB", name: "United Kingdom"),
        TMDBRegion(code: "CA", name: "Canada"),
        TMDBRegion(code: "AU", name: "Australia"),
        TMDBRegion(code: "DE", name: "Germany"),
        TMDBRegion(code: "FR", name: "France"),
        TMDBRegion(code: "JP", name: "Japan"),
        TMDBRegion(code: "BR", name: "Brazil"),
        TMDBRegion(code: "MX", name: "Mexico")
    ]

    static let `default` = all[0]

    static func named(_ code: String) -> TMDBRegion? {
        all.first { $0.code == code }
    }
}

// MARK: - Media kind

/// Which catalogue a row shows: theatrical movies or TV series.
enum TMDBMediaKind: String, Hashable, Sendable, CaseIterable, Identifiable {
    case movie
    case tv

    var id: String { rawValue }

    /// Label for a toggle button.
    var label: String {
        switch self {
        case .movie: "Movies"
        case .tv: "Series"
        }
    }

    var singular: String {
        switch self {
        case .movie: "Movie"
        case .tv: "Series"
        }
    }
}

// MARK: - Item

/// One movie or series, normalised so a poster card only ever sees one shape.
struct TMDBItem: Identifiable, Hashable, Sendable {
    let id: Int
    let kind: TMDBMediaKind
    let title: String
    /// Raw `yyyy-MM-dd`, as TMDB returns it. Kept raw so a caption can decide
    /// how much of it to show.
    let releaseDate: String?
    let posterPath: String?
    let backdropPath: String?
    let rating: Double
    let overview: String

    var posterURL: URL? {
        guard let posterPath else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w342\(posterPath)")
    }

    var backdropURL: URL? {
        guard let backdropPath else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w780\(backdropPath)")
    }

    /// The release date trimmed to `MMM d`, for a caption.
    var shortDate: String {
        guard let releaseDate, releaseDate.count >= 10 else { return "" }
        let parts = releaseDate.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), let day = Int(parts[2]) else { return releaseDate }
        let names = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard month >= 1, month <= 12 else { return releaseDate }
        return "\(names[month]) \(day)"
    }

    /// The four-digit year, or nil when unknown.
    var year: String? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return String(releaseDate.prefix(4))
    }

    var detailURL: URL {
        URL(string: "https://www.themoviedb.org/\(kind.rawValue)/\(id)")!
    }
}

// MARK: - Person

/// One credited human, normalised for a photo tile.
struct TMDBPerson: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    /// `character` for cast; `job · department` for crew.
    let role: String
    let profileURL: URL?

    init(id: Int, name: String, role: String, profilePath: String?) {
        self.id = id
        self.name = name
        self.role = role
        self.profileURL = profilePath.flatMap { URL(string: "https://image.tmdb.org/t/p/w185\($0)") }
    }
}

// MARK: - Detail

/// A movie or series with everything the detail page shows, including credits.
struct TMDBDetail: Identifiable, Hashable, Sendable {
    let id: Int
    let kind: TMDBMediaKind
    let title: String
    let overview: String
    let posterURL: URL?
    let backdropURL: URL?
    let rating: Double
    let voteCount: Int
    let releaseDate: String?
    let runtimeMinutes: Int?
    let episodeCount: Int?
    let seasonCount: Int?
    let status: String?
    let homepageURL: URL?
    let originalLanguage: String?
    let genres: [String]
    let cast: [TMDBPerson]
    let crew: [TMDBPerson]
    /// YouTube key of the official trailer, if TMDB has one.
    let trailerKey: String?
    /// Where to stream or rent in the user's country, as flat names.
    let watchProviders: [String]
    /// "What to watch next" for this title.
    let recommendations: [TMDBItem]
    /// Tagline, the poster pull-quote.
    let tagline: String?
    /// Production companies, up to three.
    let studios: [String]
    /// Spoken languages as full names.
    let languages: [String]

    var year: String? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return String(releaseDate.prefix(4))
    }

    /// One line about length: runtime for movies, episode count for series.
    var lengthLine: String? {
        switch kind {
        case .movie:
            guard let runtimeMinutes else { return nil }
            return "\(runtimeMinutes) min"
        case .tv:
            guard let episodeCount else { return nil }
            return episodeCount == 1 ? "1 episode" : "\(episodeCount) episodes"
        }
    }

    var detailURL: URL {
        URL(string: "https://www.themoviedb.org/\(kind.rawValue)/\(id)")!
    }
}

// MARK: - Season & episodes

/// One season of a series: summary plus its episodes when loaded.
struct TMDBSeason: Identifiable, Hashable, Sendable {
    let id: Int
    let number: Int
    let name: String
    let episodeCount: Int
    let airDate: String?
    let overview: String
    var episodes: [TMDBEpisode] = []

    var year: String? {
        guard let airDate, airDate.count >= 4 else { return nil }
        return String(airDate.prefix(4))
    }
}

/// One episode of one season.
struct TMDBEpisode: Identifiable, Hashable, Sendable {
    let id: Int
    let number: Int
    let name: String
    let airDate: String?
    let rating: Double
    let overview: String
    let stillURL: URL?

    var shortDate: String {
        guard let airDate, airDate.count >= 10 else { return "" }
        let parts = airDate.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), let day = Int(parts[2]) else { return airDate }
        let names = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard month >= 1, month <= 12 else { return airDate }
        return "\(names[month]) \(day)"
    }
}

// MARK: - Errors

enum TMDBError: Error, LocalizedError {
    case notConfigured
    case invalidResponse
    case http(Int)
    case decoding

    var errorDescription: String? {
        switch self {
        case .notConfigured: "No credential"
        case .invalidResponse: "TMDB sent something unreadable"
        case .http(let code): "TMDB returned \(code)"
        case .decoding: "Could not read TMDB's response"
        }
    }
}

// MARK: - Client

/// Talks to TMDB. Held once per droplet instance, not per view: the views
/// are rebuilt on every host broadcast, and a client per view would throw
/// the URL session away each time.
///
/// `@unchecked Sendable`: every call originates from the main-actor droplet
/// (`configure` from `applyPreferences()`, the fetch methods from a `Task`
/// the droplet starts), never concurrently, so there is no real data race
/// to check for — the compiler just cannot see that from this leaf type.
final class TMDBClient: @unchecked Sendable {
    private var credential: TMDBCredential?
    private var language = "en-US"
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    var isConfigured: Bool { credential != nil }

    func configure(credential: TMDBCredential?, language: String) {
        self.credential = credential
        self.language = language
    }

    /// Verifies the stored credential by asking for TMDB's configuration,
    /// the cheapest authenticated endpoint it has.
    func verifyCredential() async throws {
        _ = try await request(path: "/configuration", query: [:])
    }

    // MARK: Sections

    /// What the world is watching this week, for either catalogue.
    func trending(_ kind: TMDBMediaKind) async throws -> [TMDBItem] {
        try await fetchList(path: "/trending/\(kind.rawValue)/week", query: [:], kind: kind)
    }

    /// Releasing soon: movies heading to theatres, series airing next.
    func upcoming(_ kind: TMDBMediaKind, region: TMDBRegion? = nil) async throws -> [TMDBItem] {
        switch kind {
        case .movie:
            var query: [String: String] = ["page": "1"]
            if let region { query["region"] = region.code }
            return try await fetchList(path: "/movie/upcoming", query: query, kind: kind)
        case .tv:
            return try await fetchList(path: "/tv/on_the_air", query: ["page": "1"], kind: kind)
        }
    }

    /// In theatres right now, in the user's country.
    func nowPlaying(region: TMDBRegion) async throws -> [TMDBItem] {
        try await fetchList(
            path: "/movie/now_playing",
            query: ["region": region.code, "page": "1"],
            kind: .movie
        )
    }

    /// The freshest digitally-released titles, from the last four months.
    func latestDigital(_ kind: TMDBMediaKind, region: TMDBRegion? = nil) async throws -> [TMDBItem] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let today = formatter.string(from: Date())
        let early = formatter.string(from: Date().addingTimeInterval(-120 * 86_400))

        switch kind {
        case .movie:
            var query: [String: String] = [
                "with_release_type": "4",
                "release_date.gte": early,
                "release_date.lte": today,
                "sort_by": "release_date.desc",
                "page": "1"
            ]
            if let region { query["region"] = region.code }
            return try await fetchList(path: "/discover/movie", query: query, kind: kind)
        case .tv:
            return try await fetchList(
                path: "/discover/tv",
                query: [
                    "vote_count.gte": "20",
                    "first_air_date.gte": early,
                    "first_air_date.lte": today,
                    "sort_by": "first_air_date.desc",
                    "page": "1"
                ],
                kind: kind
            )
        }
    }

    /// Full-text multi-catalogue search, used by the browse field.
    func search(_ text: String, kind: TMDBMediaKind) async throws -> [TMDBItem] {
        try await fetchList(
            path: "/search/\(kind.rawValue)",
            query: ["query": text, "include_adult": "false", "page": "1"],
            kind: kind
        )
    }

    /// Everything the detail page needs, credits included (one round trip).
    /// `region` picks whose streaming catalogues are shown.
    func detail(id: Int, kind: TMDBMediaKind, region: TMDBRegion? = nil) async throws -> TMDBDetail {
        let data = try await request(
            path: "/\(kind.rawValue)/\(id)",
            query: ["language": language, "append_to_response": "credits,videos,watch/providers,recommendations"]
        )
        let wire = try decode(WireDetail.self, from: data)
        return TMDBDetail(
            id: wire.id,
            kind: kind,
            title: wire.displayTitle,
            overview: wire.overview ?? "",
            posterURL: wire.posterPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w342\($0)") },
            backdropURL: wire.backdropPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w780\($0)") },
            rating: wire.voteAverage ?? 0,
            voteCount: wire.voteCount ?? 0,
            releaseDate: wire.displayDate,
            runtimeMinutes: wire.runtime,
            episodeCount: wire.numberOfEpisodes,
            seasonCount: wire.numberOfSeasons,
            status: wire.status,
            homepageURL: wire.homepage.flatMap { URL(string: $0) },
            originalLanguage: wire.originalLanguage,
            genres: wire.genres?.map(\.name) ?? [],
            cast: wire.credits?.cast?.prefix(12).map { TMDBPerson(id: $0.id, name: $0.name, role: $0.character ?? "Cast", profilePath: $0.profilePath) } ?? [],
            crew: wire.credits?.crew?.prefix(12).map { TMDBPerson(id: $0.id, name: $0.name, role: [$0.job, $0.department].compactMap { $0 }.joined(separator: " · "), profilePath: $0.profilePath) } ?? [],
            trailerKey: wire.videos?.officialTrailerKey,
            watchProviders: watchProviderNames(wire.watchProviders, region: region),
            recommendations: wire.recommendations?.results?.prefix(12).map { TMDBItem(
                id: $0.id,
                kind: kind,
                title: $0.displayTitle,
                releaseDate: $0.displayDate,
                posterPath: $0.posterPath,
                backdropPath: $0.backdropPath,
                rating: $0.voteAverage ?? 0,
                overview: $0.overview ?? ""
            ) } ?? [],
            tagline: wire.tagline,
            studios: wire.productionCompanies?.prefix(3).compactMap(\.name) ?? [],
            languages: wire.spokenLanguages?.compactMap(\.name) ?? []
        )
    }

    /// Flat provider names for `region`'s stream/rent/buy sets.
    private func watchProviderNames(_ providers: WireWatchProviders?, region: TMDBRegion?) -> [String] {
        guard let providers, let region else { return [] }
        guard let flat = providers.results?[region.code] else { return [] }
        let sets = (flat.flatrate ?? []) + (flat.rent ?? []) + (flat.buy ?? [])
        var seen = Set<String>()
        return sets.compactMap { $0.providerName }.filter { seen.insert($0).inserted }
    }

    /// One season of a series with every episode in it.
    func season(showID: Int, number: Int) async throws -> TMDBSeason {
        let data = try await request(
            path: "/tv/\(showID)/season/\(number)",
            query: ["language": language]
        )
        let wire = try decode(WireSeason.self, from: data)
        return TMDBSeason(
            id: wire.id,
            number: wire.seasonNumber,
            name: wire.name,
            episodeCount: wire.episodeCount ?? (wire.episodes?.count ?? 0),
            airDate: wire.airDate,
            overview: wire.overview ?? "",
            episodes: (wire.episodes ?? []).map { ep in
                TMDBEpisode(
                    id: ep.id,
                    number: ep.episodeNumber,
                    name: ep.name,
                    airDate: ep.airDate,
                    rating: ep.voteAverage ?? 0,
                    overview: ep.overview ?? "",
                    stillURL: ep.stillPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w300\($0)") }
                )
            }
        )
    }

    // MARK: Transport

    private func fetchList(path: String, query: [String: String], kind: TMDBMediaKind) async throws -> [TMDBItem] {
        var q = query
        q["language"] = language
        if q["page"] == nil { q["page"] = "1" }
        let data = try await request(path: path, query: q)
        let page = try decode(WirePage.self, from: data)
        return page.results.map { item in
            TMDBItem(
                id: item.id,
                kind: kind,
                title: item.displayTitle,
                releaseDate: item.displayDate,
                posterPath: item.posterPath,
                backdropPath: item.backdropPath,
                rating: item.voteAverage ?? 0,
                overview: item.overview ?? ""
            )
        }
    }

    private func request(path: String, query: [String: String]) async throws -> Data {
        guard let credential else { throw TMDBError.notConfigured }

        var components = URLComponents(string: "https://api.themoviedb.org/3\(path)")!
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var headers: [String: String] = [:]

        switch credential.kind {
        case .v3Key:
            items.append(URLQueryItem(name: "api_key", value: credential.raw))
        case .v4Token:
            headers["Authorization"] = "Bearer \(credential.raw)"
        }
        components.queryItems = items

        guard let url = components.url else { throw TMDBError.invalidResponse }
        var request = URLRequest(url: url)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TMDBError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw TMDBError.http(http.statusCode) }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw TMDBError.decoding
        }
    }
}

// MARK: - Wire types

private struct WirePage: Decodable {
    let results: [WireItem]
}

/// A row from either catalogue: movies carry `title`/`release_date`, series
/// carry `name`/`first_air_date`. The normaliser picks whichever is present.
private struct WireItem: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let releaseDate: String?
    let firstAirDate: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let overview: String?

    var displayTitle: String { title ?? name ?? "Untitled" }
    var displayDate: String? { releaseDate ?? firstAirDate }

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
    }
}

private struct WireDetail: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let releaseDate: String?
    let firstAirDate: String?
    let runtime: Int?
    let numberOfEpisodes: Int?
    let numberOfSeasons: Int?
    let status: String?
    let homepage: String?
    let originalLanguage: String?
    let genres: [WireGenre]?
    let credits: WireCredits?
    let videos: WireVideos?
    let watchProviders: WireWatchProviders?
    let recommendations: WireRecommendations?
    let tagline: String?
    let productionCompanies: [WireCompany]?
    let spokenLanguages: [WireSpokenLanguage]?

    var displayTitle: String { title ?? name ?? "Untitled" }
    var displayDate: String? { releaseDate ?? firstAirDate }

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, runtime, status, homepage, genres, credits, videos, tagline
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case numberOfEpisodes = "number_of_episodes"
        case numberOfSeasons = "number_of_seasons"
        case originalLanguage = "original_language"
        case watchProviders = "watch/providers"
        case recommendations = "recommendations"
        case productionCompanies = "production_companies"
        case spokenLanguages = "spoken_languages"
    }
}

private struct WireVideos: Decodable {
    let results: [WireVideo]?
}

private struct WireVideo: Decodable {
    let key: String?
    let name: String?
    let site: String?
    let type: String?
    let official: Bool?
}

extension WireVideos {
    /// The official trailer YouTube key: prefer Official+Trailer, else any
    /// Trailer, else any YouTube video.
    var officialTrailerKey: String? {
        let trailers = (results ?? []).filter { $0.site == "YouTube" && $0.type == "Trailer" }
        if let official = trailers.first(where: { $0.official == true }), let key = official.key, !key.isEmpty {
            return key
        }
        if let any = trailers.first, let key = any.key, !key.isEmpty { return key }
        if let any = (results ?? []).first(where: { $0.site == "YouTube" }), let key = any.key, !key.isEmpty {
            return key
        }
        return nil
    }
}

private struct WireWatchProviders: Decodable {
    struct Region: Decodable {
        let flatrate: [WireProvider]?
        let rent: [WireProvider]?
        let buy: [WireProvider]?
    }
    let results: [String: Region]?
}

private struct WireProvider: Decodable {
    let providerName: String?
    enum CodingKeys: String, CodingKey {
        case providerName = "provider_name"
    }
}

private struct WireRecommendations: Decodable {
    let results: [WireItem]?
}

private struct WireCompany: Decodable {
    let name: String
}

private struct WireSeason: Decodable {
    let id: Int
    let name: String
    let seasonNumber: Int
    let episodeCount: Int?
    let airDate: String?
    let overview: String?
    let episodes: [WireEpisode]?

    enum CodingKeys: String, CodingKey {
        case id, name, overview, episodes
        case seasonNumber = "season_number"
        case episodeCount = "episode_count"
        case airDate = "air_date"
    }
}

private struct WireEpisode: Decodable {
    let id: Int
    let name: String
    let episodeNumber: Int
    let airDate: String?
    let voteAverage: Double?
    let overview: String?
    let stillPath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, overview
        case episodeNumber = "episode_number"
        case airDate = "air_date"
        case voteAverage = "vote_average"
        case stillPath = "still_path"
    }
}

private struct WireSpokenLanguage: Decodable {
    let name: String?
}

private struct WireGenre: Decodable {
    let name: String
}

private struct WireCredits: Decodable {
    let cast: [WirePerson]?
    let crew: [WirePerson]?
}

private struct WirePerson: Decodable {
    let id: Int
    let name: String
    let character: String?
    let job: String?
    let department: String?
    let profilePath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, character, job, department
        case profilePath = "profile_path"
    }
}
