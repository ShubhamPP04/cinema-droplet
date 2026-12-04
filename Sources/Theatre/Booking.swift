//
//  Booking.swift
//  Theatre
//
//  Where to book, in India: links into District and BookMyShow for the
//  user's city. Neither offers a public API, so Theatre never reads their
//  showtimes. It opens their pages, which both allow, and finds a film's exact
//  District page from District's own public sitemaps.
//

import Foundation

// MARK: - City

/// A city as District names it in its URLs (`mumbai`, `new-delhi`).
struct City: Hashable, Identifiable, Sendable {
    let slug: String

    var id: String { slug }

    /// "Navi Mumbai" from `navi-mumbai`.
    var name: String {
        slug.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// BookMyShow's name for the same city, where it differs. Checked on
    /// in.bookmyshow.com; an unknown city opens BookMyShow's India page.
    var bookMyShowSlug: String {
        switch slug {
        case "gurgaon": "national-capital-region-ncr"
        case "vizag": "vizag-visakhapatnam"
        default: slug
        }
    }

    /// The cities most people pick, listed first. Every one is a District
    /// city; the full list comes from District's sitemap.
    static let popular: [City] = [
        "mumbai", "new-delhi", "bengaluru", "hyderabad", "chennai", "kolkata", "pune",
        "ahmedabad", "kochi", "chandigarh", "jaipur", "lucknow", "gurgaon", "noida",
        "navi-mumbai", "thane", "vizag", "coimbatore", "indore", "surat", "nagpur",
        "bhubaneswar", "goa"
    ].map(City.init(slug:))
}

// MARK: - Links

/// The booking pages for one film in one city.
struct BookingLinks: Equatable, Sendable {
    let district: URL
    /// `true` when `district` is the film's own page, `false` when it is the
    /// city's film list because District has no single page for this title.
    let districtIsExact: Bool
    let bookMyShow: URL

    static func city(_ city: City) -> URL {
        URL(string: "https://www.district.in/movies/\(city.slug)-movie-tickets")!
    }

    static func cinemas(in city: City) -> URL {
        URL(string: "https://www.district.in/movies/cinemas-in-\(city.slug)")!
    }

    static func bookMyShow(_ city: City) -> URL {
        URL(string: "https://in.bookmyshow.com/explore/movies-\(city.bookMyShowSlug)")!
    }
}

// MARK: - District catalogue

/// District's public sitemaps, cached in the droplet's container.
///
/// The city list is small and changes rarely, so it is kept for a week. The
/// film list is 4.7 MB, so it is fetched only when a film's page asks for it,
/// at most once a day, and only the chosen city's entries are kept in memory.
actor DistrictCatalog {
    private static let citiesURL = URL(string: "https://cdn.district.in/sitemap/sitemap-movies-city.xml")!
    private static let filmsURL = URL(string: "https://cdn.district.in/sitemap/sitemap-movie-detail-pages.xml")!

    private let directory: URL
    private var index: (city: String, films: [String: Set<Int>])?

    init(directory: URL) {
        self.directory = directory
    }

    /// Every city District sells tickets in, by name.
    func cities() async -> [City] {
        guard let data = await cached(Self.citiesURL, file: "district-cities.xml", maxAge: 7 * 86_400) else { return [] }
        var slugs = Set<String>()
        Self.scan(data, marker: "-movie-tickets</loc>") { slug, _ in slugs.insert(slug) }
        return slugs.map(City.init(slug:)).sorted { $0.name < $1.name }
    }

    /// The film's own District page in `city`, when exactly one District film
    /// in that city has the title, or one of the alternates; otherwise `nil`.
    /// A near miss never opens the wrong film.
    func filmPage(titles: [String], city: City) async -> URL? {
        let films: [String: Set<Int>]
        if let index, index.city == city.slug {
            films = index.films
        } else {
            guard let data = await cached(Self.filmsURL, file: "district-films.xml", maxAge: 86_400) else { return nil }
            var found: [String: Set<Int>] = [:]
            Self.scan(data, marker: "-movie-tickets-in-\(city.slug)-MV") { slug, id in
                if let id { found[slug, default: []].insert(id) }
            }
            films = found
            index = (city.slug, films)
        }
        for slug in Set(titles.map(Self.slug)) where !slug.isEmpty {
            if let ids = films[slug], ids.count == 1, let id = ids.first {
                return URL(string: "https://www.district.in/movies/\(slug)-movie-tickets-in-\(city.slug)-MV\(id)")
            }
        }
        return nil
    }

    // MARK: Parsing

    /// Calls `body` with the slug of every `/movies/<slug><marker>` link in
    /// `data`, and the number right after the marker when there is one.
    ///
    /// Works on the bytes: the film list is 4.7 MB, and it is memory-mapped
    /// rather than read, so the scan never holds a copy of it or splits it
    /// into thousands of strings. Only the chosen city's entries are kept.
    private static func scan(_ data: Data, marker: String, body: (String, Int?) -> Void) {
        let markerBytes = Data(marker.utf8)
        let prefix = Data("/movies/".utf8)
        var from = data.startIndex
        while let match = data.range(of: markerBytes, in: from..<data.endIndex) {
            from = match.upperBound
            // The entry's own "/movies/" is the nearest one before the marker.
            let window = max(data.startIndex, match.lowerBound - 300)..<match.lowerBound
            guard let open = data.range(of: prefix, options: .backwards, in: window) else { continue }
            let slug = String(decoding: data[open.upperBound..<match.lowerBound], as: UTF8.self)
            var number = 0
            var digits = 0
            var index = match.upperBound
            while index < data.endIndex, (48...57).contains(data[index]) {
                number = number * 10 + Int(data[index] - 48)
                digits += 1
                index += 1
            }
            body(slug, digits > 0 ? number : nil)
        }
    }

    /// A title the way District writes it in a URL: "Dune: Part Three" is
    /// `dune-part-three`, "Romeo & Juliet" is `romeo-and-juliet`.
    static func slug(_ title: String) -> String {
        let folded = title
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
        var slug = ""
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                slug.unicodeScalars.append(scalar)
            } else if !slug.isEmpty, slug.last != "-" {
                slug.append("-")
            }
        }
        if slug.last == "-" { slug.removeLast() }
        return slug
    }

    // MARK: Cache

    /// The file at `remote`, from the container when it is fresh enough,
    /// otherwise downloaded straight to disk. A failed download falls back to
    /// an older copy. Read memory-mapped, so it costs pages, not a copy.
    private func cached(_ remote: URL, file: String, maxAge: TimeInterval) async -> Data? {
        let local = directory.appendingPathComponent(file)
        let modified = (try? local.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let isFresh = modified.map { Date().timeIntervalSince($0) < maxAge } ?? false
        if !isFresh,
           let (download, response) = try? await URLSession.shared.download(from: remote),
           (response as? HTTPURLResponse)?.statusCode == 200,
           Self.isSitemap(download) {
            let files = FileManager.default
            try? files.createDirectory(at: directory, withIntermediateDirectories: true)
            try? files.removeItem(at: local)
            try? files.moveItem(at: download, to: local)
        }
        return try? Data(contentsOf: local, options: .alwaysMapped)
    }

    /// A sitemap starts with its XML declaration or `<urlset`. A 200 that
    /// carries an error or challenge page is not cached, so an older good
    /// copy keeps working.
    private static func isSitemap(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        let head = String(decoding: (try? handle.read(upToCount: 256)) ?? Data(), as: UTF8.self)
        return head.contains("<urlset") || head.hasPrefix("<?xml")
    }
}
