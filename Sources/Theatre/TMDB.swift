//
//  TMDB.swift
//  Theatre
//
//  The Movie Database, theatrical releases only. Every list is a
//  `/discover/movie` query filtered to release types 2 and 3 (limited and
//  theatrical) in one country, so streaming and digital premieres never
//  appear.
//

import Foundation

// MARK: - Credential

/// A TMDB credential in either shape TMDB issues: a 32-character v3 API key,
/// sent as `api_key`, or a v4 read access token (a JWT, so it has dots), sent
/// as a bearer header. Telling them apart keeps the settings to one field.
struct TMDBCredential: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case apiKey
        case accessToken
    }

    let value: String
    let kind: Kind

    init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        value = trimmed
        kind = trimmed.contains(".") ? .accessToken : .apiKey
    }
}

// MARK: - Country

/// An ISO 3166-1 country whose theatres the lists come from.
struct Country: Hashable, Identifiable, Sendable {
    let code: String

    var id: String { code }

    var name: String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    /// The flag, from the code's two letters as regional indicator symbols.
    var flag: String {
        String(String.UnicodeScalarView(code.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }))
    }

    /// Every two-letter region the system knows, by localized name.
    static let all: [Country] = Locale.Region.isoRegions
        .map(\.identifier)
        .filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }
        .map(Country.init(code:))
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    /// This Mac's region, or the United States when it has none TMDB knows.
    static var system: Country {
        let code = Locale.current.region?.identifier ?? ""
        return all.first { $0.code == code } ?? Country(code: "US")
    }

    static func named(_ code: String) -> Country? {
        all.first { $0.code == code }
    }
}

// MARK: - Lists

/// The two lists Theatre shows.
enum Showing: String, CaseIterable, Hashable, Identifiable, Sendable {
    case nowPlaying
    case upcoming

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nowPlaying: "Now playing"
        case .upcoming: "Upcoming"
        }
    }

    var systemImage: String {
        switch self {
        case .nowPlaying: "popcorn"
        case .upcoming: "calendar"
        }
    }
}

// MARK: - Models

struct Movie: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    /// The date to show for the film. In the theatre lists it is the
    /// country's opening as far as the list can tell: discover returns the
    /// film's first release anywhere, so it is kept only when it falls inside
    /// the list's own window, and `nil` otherwise. In a filmography it is the
    /// first release. The film's page has the exact local date.
    let releaseDate: Date?
    let posterPath: String?
    let rating: Double

    func posterURL(width: Int) -> URL? {
        TMDBClient.imageURL(posterPath, width: width)
    }
}

struct MoviePage: Sendable {
    let movies: [Movie]
    let totalPages: Int
}

struct CastMember: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let character: String
    let profileURL: URL?
}

struct MovieDetail: Sendable {
    let id: Int
    let title: String
    /// The title in the film's own language, which District often uses.
    let originalTitle: String
    let tagline: String?
    let overview: String
    let posterURL: URL?
    let runtimeMinutes: Int?
    let genres: [String]
    let rating: Double
    let voteCount: Int
    /// The country's first theatrical (or limited) release, falling back to
    /// the film's primary release date.
    let releaseDate: Date?
    /// The country's age certificate for that release, when TMDB has one.
    let certification: String?
    let directors: [String]
    let cast: [CastMember]
    let trailerURL: URL?
    let pageURL: URL

    var runtimeText: String? {
        guard let runtimeMinutes, runtimeMinutes > 0 else { return nil }
        let hours = runtimeMinutes / 60
        let minutes = runtimeMinutes % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}

/// One film in a person's filmography, with what they did on it.
struct Credit: Identifiable, Hashable, Sendable {
    let movie: Movie
    /// The character they played, or their job ("Director").
    let role: String

    var id: Int { movie.id }
}

struct PersonDetail: Sendable {
    let id: Int
    let name: String
    let biography: String
    let knownFor: String?
    let birthday: Date?
    let deathday: Date?
    let placeOfBirth: String?
    let profileURL: URL?
    /// Every film they acted in or directed, newest first, unreleased ones
    /// at the top.
    let films: [Credit]
    let pageURL: URL
}

enum TMDBError: LocalizedError {
    case noCredential
    case unreadable
    case refused(Int, String?)

    var errorDescription: String? {
        switch self {
        case .noCredential: "No TMDB key"
        case .unreadable: "TMDB sent something unreadable"
        case .refused(let code, let message): message ?? "TMDB answered \(code)"
        }
    }
}

// MARK: - Client

/// An immutable client. A fetch in flight keeps the credential and country
/// it started with, so changing either mid-request cannot mix two answers.
struct TMDBClient: Sendable {
    let credential: TMDBCredential
    let country: Country

    /// How far back a film can have opened in the country and still count as
    /// playing: the lookback TMDB's own per-country Now Playing list uses
    /// (`/movie/now_playing` reports `dates.minimum` as today minus 37 days).
    /// Unlike that list, nothing opening after today is included.
    private static let nowPlayingWindowDays = 37
    /// How far ahead Upcoming looks.
    private static let upcomingWindowDays = 180
    /// Pages beyond this are films nobody scrolls to.
    static let maximumPages = 10

    // MARK: Requests

    func verify() async throws {
        _ = try await get("/configuration", query: [:])
    }

    func page(_ showing: Showing, page: Int) async throws -> MoviePage {
        let window: (from: Int, to: Int) = switch showing {
        case .nowPlaying: (-Self.nowPlayingWindowDays, 0)
        case .upcoming: (1, Self.upcomingWindowDays)
        }
        // With `region` set, the release-date bounds apply to that country's
        // releases of the types in `with_release_type`, not the world premiere.
        let data = try await get("/discover/movie", query: [
            "region": country.code,
            "with_release_type": "2|3",
            "release_date.gte": Self.day(offset: window.from),
            "release_date.lte": Self.day(offset: window.to),
            "sort_by": "popularity.desc",
            "include_adult": "false",
            "include_video": "false",
            "page": String(page)
        ])
        let wire = try Self.decode(WirePage.self, from: data)
        let calendar = Calendar.current
        let opens = calendar.startOfDay(for: calendar.date(byAdding: .day, value: window.from, to: Date()) ?? Date())
        let closes = calendar.startOfDay(for: calendar.date(byAdding: .day, value: window.to, to: Date()) ?? Date())
        return MoviePage(
            movies: wire.results.map { item in
                let released = item.releaseDate.flatMap(Self.parseDay)
                return Movie(
                    id: item.id,
                    title: item.title,
                    releaseDate: released.flatMap { (opens...closes).contains($0) ? $0 : nil },
                    posterPath: item.posterPath,
                    rating: item.voteAverage ?? 0
                )
            },
            totalPages: wire.totalPages
        )
    }

    func detail(_ id: Int) async throws -> MovieDetail {
        let data = try await get("/movie/\(id)", query: ["append_to_response": "credits,videos,release_dates"])
        let wire = try Self.decode(WireDetail.self, from: data)

        let local = wire.releaseDates?.results
            .first { $0.iso31661 == country.code }?
            .releaseDates
            .filter { $0.type == 2 || $0.type == 3 }
            .compactMap { entry in Self.parseDay(entry.releaseDate).map { (date: $0, certification: entry.certification) } }
            .min { $0.date < $1.date }

        let trailer = wire.videos?.results.first { $0.site == "YouTube" && $0.type == "Trailer" && $0.official == true }
            ?? wire.videos?.results.first { $0.site == "YouTube" && $0.type == "Trailer" }

        return MovieDetail(
            id: wire.id,
            title: wire.title,
            originalTitle: wire.originalTitle ?? wire.title,
            tagline: wire.tagline.flatMap { $0.isEmpty ? nil : $0 },
            overview: wire.overview ?? "",
            posterURL: Self.imageURL(wire.posterPath, width: 342),
            runtimeMinutes: wire.runtime,
            genres: wire.genres.map(\.name),
            rating: wire.voteAverage ?? 0,
            voteCount: wire.voteCount ?? 0,
            releaseDate: local?.date ?? wire.releaseDate.flatMap(Self.parseDay),
            certification: local?.certification.flatMap { $0.isEmpty ? nil : $0 },
            directors: wire.credits?.crew.filter { $0.job == "Director" }.map(\.name) ?? [],
            cast: (wire.credits?.cast ?? []).prefix(20).map {
                CastMember(id: $0.id, name: $0.name, character: $0.character ?? "", profileURL: Self.imageURL($0.profilePath, width: 185))
            },
            trailerURL: trailer.flatMap { URL(string: "https://www.youtube.com/watch?v=\($0.key)") },
            pageURL: URL(string: "https://www.themoviedb.org/movie/\(wire.id)")!
        )
    }

    func person(_ id: Int) async throws -> PersonDetail {
        let data = try await get("/person/\(id)", query: ["append_to_response": "movie_credits"])
        let wire = try Self.decode(WirePerson.self, from: data)

        // Acting first, then directing, one entry per film.
        var seen = Set<Int>()
        var films: [Credit] = []
        let acted = (wire.movieCredits?.cast ?? []).map { ($0, $0.character ?? "") }
        let directed = (wire.movieCredits?.crew ?? []).filter { $0.job == "Director" }.map { ($0, "Director") }
        for (film, role) in acted + directed where seen.insert(film.id).inserted {
            films.append(Credit(
                movie: Movie(
                    id: film.id,
                    title: film.title,
                    releaseDate: film.releaseDate.flatMap(Self.parseDay),
                    posterPath: film.posterPath,
                    rating: film.voteAverage ?? 0
                ),
                role: role
            ))
        }
        // Newest first; films without a date yet are announced, so they lead.
        films.sort { lhs, rhs in
            switch (lhs.movie.releaseDate, rhs.movie.releaseDate) {
            case let (l?, r?): l > r
            case (nil, _?): true
            default: false
            }
        }

        return PersonDetail(
            id: wire.id,
            name: wire.name,
            biography: wire.biography ?? "",
            knownFor: wire.knownForDepartment.flatMap { $0.isEmpty ? nil : $0 },
            birthday: wire.birthday.flatMap(Self.parseDay),
            deathday: wire.deathday.flatMap(Self.parseDay),
            placeOfBirth: wire.placeOfBirth.flatMap { $0.isEmpty ? nil : $0 },
            profileURL: Self.imageURL(wire.profilePath, width: 342),
            films: films,
            pageURL: URL(string: "https://www.themoviedb.org/person/\(wire.id)")!
        )
    }

    // MARK: Transport

    /// Titles in the system language, spelled for the chosen country
    /// (`en-IN`, `fr-CA`).
    private var language: String {
        "\(Locale.current.language.languageCode?.identifier ?? "en")-\(country.code)"
    }

    private func get(_ path: String, query: [String: String]) async throws -> Data {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.themoviedb.org"
        components.path = "/3\(path)"
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "language", value: language))
        if credential.kind == .apiKey {
            items.append(URLQueryItem(name: "api_key", value: credential.value))
        }
        components.queryItems = items
        guard let url = components.url else { throw TMDBError.unreadable }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if credential.kind == .accessToken {
            request.setValue("Bearer \(credential.value)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TMDBError.unreadable }
        guard (200...299).contains(http.statusCode) else {
            let message = (try? Self.decode(WireError.self, from: data))?.statusMessage
            throw TMDBError.refused(http.statusCode, message)
        }
        return data
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw TMDBError.unreadable
        }
    }

    // MARK: Dates and images

    static func imageURL(_ path: String?, width: Int) -> URL? {
        path.flatMap { URL(string: "https://image.tmdb.org/t/p/w\(width)\($0)") }
    }

    /// TMDB's calendar days, read and written on this Mac's calendar so
    /// "today" and a release day are the days the user lives in.
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// `yyyy-MM-dd` for today plus `offset` days.
    private static func day(offset: Int) -> String {
        dayFormatter.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date())
    }

    /// A day (`2026-03-14`) or a release instant (`2026-03-14T00:00:00.000Z`,
    /// whose time is TMDB's placeholder midnight UTC) as its calendar day.
    private static func parseDay(_ text: String) -> Date? {
        text.count >= 10 ? dayFormatter.date(from: String(text.prefix(10))) : nil
    }
}

// MARK: - Wire types

private struct WirePage: Decodable {
    let results: [WireMovie]
    let totalPages: Int
}

private struct WireMovie: Decodable {
    let id: Int
    let title: String
    let releaseDate: String?
    let posterPath: String?
    let voteAverage: Double?
}

private struct WireError: Decodable {
    let statusMessage: String?
}

private struct WireDetail: Decodable {
    struct Genre: Decodable { let name: String }
    struct Credits: Decodable {
        struct Cast: Decodable {
            let id: Int
            let name: String
            let character: String?
            let profilePath: String?
        }
        struct Crew: Decodable {
            let name: String
            let job: String
        }
        let cast: [Cast]
        let crew: [Crew]
    }
    struct Videos: Decodable {
        struct Video: Decodable {
            let key: String
            let site: String
            let type: String
            let official: Bool?
        }
        let results: [Video]
    }
    struct ReleaseDates: Decodable {
        struct Country: Decodable {
            struct Entry: Decodable {
                let certification: String?
                let releaseDate: String
                let type: Int
            }
            let iso31661: String
            let releaseDates: [Entry]
        }
        let results: [Country]
    }

    let id: Int
    let title: String
    let originalTitle: String?
    let tagline: String?
    let overview: String?
    let posterPath: String?
    let runtime: Int?
    let genres: [Genre]
    let voteAverage: Double?
    let voteCount: Int?
    let releaseDate: String?
    let credits: Credits?
    let videos: Videos?
    let releaseDates: ReleaseDates?
}

private struct WirePerson: Decodable {
    struct Credits: Decodable {
        struct Film: Decodable {
            let id: Int
            let title: String
            let releaseDate: String?
            let posterPath: String?
            let voteAverage: Double?
            let character: String?
            let job: String?
        }
        let cast: [Film]
        let crew: [Film]
    }

    let id: Int
    let name: String
    let biography: String?
    let knownForDepartment: String?
    let birthday: String?
    let deathday: String?
    let placeOfBirth: String?
    let profilePath: String?
    let movieCredits: Credits?
}
