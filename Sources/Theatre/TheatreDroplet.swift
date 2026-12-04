//
//  TheatreDroplet.swift
//  Theatre
//
//  What is showing in theatres, and what opens soon, in one country.
//
//  The droplet owns every list and fetch; the shelf widget, the browser and
//  the settings pane are views over it, so they always agree.
//

import Combine
import DroppyKit
import SwiftUI

/// The class Droppy's loader instantiates, named in the bundle's
/// `NSPrincipalClass`. Keep it empty: it runs before the host is ready.
@objc(TheatrePrincipal)
public final class TheatrePrincipal: NSObject, DropletPrincipal {
    public override init() { super.init() }

    @MainActor public func makeDroplet() -> AnyObject { TheatreDroplet() }
}

/// One list's films, as far as they have been paged in.
struct Feed {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    var movies: [Movie] = []
    var pagesLoaded = 0
    var totalPages = 1
    var phase: Phase = .idle
    var loadedAt: Date?

    var canLoadMore: Bool {
        phase == .loaded && pagesLoaded < min(totalPages, TMDBClient.maximumPages)
    }
}

/// A page opened on top of the browser's grid.
enum BrowserPage: Hashable {
    case movie(Movie)
    case person(CastMember)

    var title: String {
        switch self {
        case .movie(let movie): movie.title
        case .person(let member): member.name
        }
    }

    var systemImage: String {
        switch self {
        case .movie: "film"
        case .person: "person.crop.circle"
        }
    }
}

/// Where the TMDB key stands, for the settings pane.
enum KeyStatus: Equatable {
    case missing
    /// Stored, and not checked this session.
    case saved
    case checking
    case valid
    case invalid(String)

    var label: String {
        switch self {
        case .missing: "No key"
        case .saved: "Saved"
        case .checking: "Checking…"
        case .valid: "Connected"
        case .invalid(let message): message
        }
    }
}

@MainActor
public final class TheatreDroplet: NSObject, ObservableObject, Droplet {
    /// Must equal `id` in droplet.json and the bundle's `DroppyDropletID`.
    public nonisolated static let id: DropletID = "theatre"

    static let browserID: ExpandedSurfaceID = "browser"

    /// Theatrical lists move over days; three hours keeps them fresh without
    /// asking TMDB every time the shelf opens.
    private static let staleInterval: TimeInterval = 3 * 60 * 60
    private static let countryKey = "country"
    private static let cityKey = "city"

    private var host: DropletHost?

    // MARK: State

    @Published private(set) var credential: TMDBCredential?
    @Published private(set) var keyStatus: KeyStatus = .missing
    @Published private(set) var country: Country = .system
    /// `true` when the country follows this Mac's region.
    @Published private(set) var followsSystemCountry = true
    @Published private(set) var feeds: [Showing: Feed] = [:]
    /// The city the booking buttons open District and BookMyShow for. India
    /// only: neither sells tickets anywhere else.
    @Published private(set) var city: City?
    /// Every city District sells in, once the settings pane has asked for
    /// them; the popular ones until then.
    @Published private(set) var cities: [City] = City.popular

    /// The browser's tab, and the pages opened on top of it: a film, then a
    /// person from its cast, then one of their films, and so on.
    @Published var tab: Showing = .nowPlaying
    @Published private(set) var path: [BrowserPage] = []

    private var details: [Int: MovieDetail] = [:]
    private var people: [Int: PersonDetail] = [:]
    private var feedTasks: [Showing: Task<Void, Never>] = [:]
    private var keyTask: Task<Void, Never>?
    private var preferencesObserver: AnyCancellable?
    private var district: DistrictCatalog?

    /// Mounts of the shelf widget on a shelf the user can see. Lists load
    /// only while something shows them.
    private var visibleWidgets = 0
    private var isBrowserVisible = false

    // MARK: Lifecycle

    public func activate(host: DropletHost) throws {
        self.host = host
        district = DistrictCatalog(directory: host.environment.containerDirectory)
        applyPreferences()
        preferencesObserver = host.preferences.didChange
            .sink { [weak self] _ in self?.applyPreferences() }

        // The Keychain read blocks, so it stays off the main actor.
        keyTask = Task { [weak self] in
            let stored = await Task.detached(priority: .userInitiated) { Keychain.read() }.value
            guard let self, !Task.isCancelled else { return }
            let credential = TMDBCredential(stored ?? "")
            self.adopt(credential, status: credential == nil ? .missing : .saved)
        }
    }

    public func deactivate() {
        keyTask?.cancel()
        keyTask = nil
        feedTasks.values.forEach { $0.cancel() }
        feedTasks = [:]
        preferencesObserver?.cancel()
        preferencesObserver = nil
        visibleWidgets = 0
        isBrowserVisible = false
        host = nil
    }

    // MARK: Lists

    func feed(_ showing: Showing) -> Feed {
        feeds[showing] ?? Feed()
    }

    /// Loads `showing` unless it is already fresh or on its way.
    func ensureLoaded(_ showing: Showing) {
        guard credential != nil else { return }
        let feed = feed(showing)
        if feed.phase == .loading { return }
        if feed.phase == .loaded, let loadedAt = feed.loadedAt,
           Date().timeIntervalSince(loadedAt) < Self.staleInterval { return }
        load(showing, page: 1)
    }

    func reload(_ showing: Showing) {
        load(showing, page: 1)
    }

    func loadMore(_ showing: Showing) {
        let feed = feed(showing)
        guard feed.canLoadMore else { return }
        load(showing, page: feed.pagesLoaded + 1)
    }

    private func load(_ showing: Showing, page: Int) {
        guard let client else { return }
        feedTasks[showing]?.cancel()
        // A reload keeps the films on screen until the new page replaces them.
        var pending = page == 1 ? Feed(movies: feed(showing).movies) : feed(showing)
        pending.phase = .loading
        feeds[showing] = pending

        feedTasks[showing] = Task { [weak self] in
            do {
                let result = try await client.page(showing, page: page)
                guard let self, !Task.isCancelled else { return }
                var next = self.feed(showing)
                let known = page == 1 ? [] : next.movies
                let seen = Set(known.map(\.id))
                next.movies = known + result.movies.filter { !seen.contains($0.id) }
                next.pagesLoaded = page
                next.totalPages = result.totalPages
                next.phase = .loaded
                if page == 1 { next.loadedAt = Date() }
                self.feeds[showing] = next
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.feeds[showing]?.phase = .failed(Self.describe(error))
                self.host?.log.error("\(showing.rawValue) page \(page) failed: \(Self.describe(error))")
            }
        }
    }

    /// The full record of one film, fetched once per country.
    func detail(for movie: Movie) async throws -> MovieDetail {
        if let cached = details[movie.id] { return cached }
        guard let client else { throw TMDBError.noCredential }
        let detail = try await client.detail(movie.id)
        // The country may have changed while the request was out.
        if client.country == country { details[movie.id] = detail }
        return detail
    }

    /// A person and their films, fetched once.
    func person(for member: CastMember) async throws -> PersonDetail {
        if let cached = people[member.id] { return cached }
        guard let client else { throw TMDBError.noCredential }
        let person = try await client.person(member.id)
        people[member.id] = person
        return person
    }

    private var client: TMDBClient? {
        credential.map { TMDBClient(credential: $0, country: country) }
    }

    // MARK: Visibility

    func widgetVisibilityDidChange(_ visible: Bool) {
        visibleWidgets = max(0, visibleWidgets + (visible ? 1 : -1))
        if visible { ensureLoaded(.nowPlaying) }
    }

    func browserVisibilityDidChange(_ visible: Bool) {
        isBrowserVisible = visible
        if visible { ensureLoaded(tab) }
    }

    func select(_ showing: Showing) {
        tab = showing
        path = []
        ensureLoaded(showing)
    }

    func push(_ page: BrowserPage) {
        path.append(page)
    }

    func back() {
        _ = path.popLast()
    }

    /// Loads what is on screen now, after the key or the country changed.
    private func loadVisible() {
        if visibleWidgets > 0 { ensureLoaded(.nowPlaying) }
        if isBrowserVisible { ensureLoaded(tab) }
    }

    // MARK: Browser

    /// Opens the browser on `showing`, with `movie` already open when the
    /// user tapped a poster.
    func presentBrowser(_ showing: Showing = .nowPlaying, movie: Movie? = nil) {
        tab = showing
        path = movie.map { [.movie($0)] } ?? []
        host?.notchSurface.presentExpandedSurface(
            ExpandedSurfacePresentationRequest(surfaceID: Self.browserID)
        )
    }

    func dismissBrowser() {
        host?.notchSurface.dismissExpandedSurface(Self.browserID)
    }

    func browserDidDismiss() {
        isBrowserVisible = false
        path = []
    }

    func open(_ url: URL) {
        host?.workspace.open(url)
    }

    func openSettings() {
        host?.workspace.openSettings()
    }

    // MARK: Country and city

    private func applyPreferences() {
        let slug = host?.preferences.value(forKey: Self.cityKey, default: "") ?? ""
        let nextCity = slug.isEmpty ? nil : City(slug: slug)
        if nextCity != city { city = nextCity }
        applyCountryPreference()
    }

    private func applyCountryPreference() {
        let code = host?.preferences.value(forKey: Self.countryKey, default: "") ?? ""
        let chosen = Country.named(code)
        followsSystemCountry = chosen == nil
        let next = chosen ?? .system
        guard next != country else { return }
        country = next
        resetLists()
        loadVisible()
    }

    /// `nil` follows this Mac's region.
    func setCountry(_ country: Country?) {
        host?.preferences.setValue(country?.code ?? "", forKey: Self.countryKey)
    }

    /// District and BookMyShow sell tickets in India only.
    var sellsTicketsHere: Bool { country.code == "IN" }

    /// `nil` clears the city.
    func setCity(_ city: City?) {
        host?.preferences.setValue(city?.slug ?? "", forKey: Self.cityKey)
    }

    /// Fills `cities` with every District city, popular ones first.
    func loadCities() async {
        guard let district, cities.count == City.popular.count else { return }
        let all = await district.cities()
        guard !all.isEmpty else { return }
        let popular = Set(City.popular)
        cities = City.popular + all.filter { !popular.contains($0) }
    }

    /// Where to book `detail` in the chosen city: its own District page when
    /// District has exactly one film by that title there, the city's films
    /// otherwise, and BookMyShow's page for the city.
    func bookingLinks(for detail: MovieDetail, in city: City) async -> BookingLinks {
        let exact = await district?.filmPage(titles: [detail.title, detail.originalTitle], city: city)
        return BookingLinks(
            district: exact ?? BookingLinks.city(city),
            districtIsExact: exact != nil,
            bookMyShow: BookingLinks.bookMyShow(city)
        )
    }

    // MARK: Key

    func saveKey(_ raw: String) {
        guard let credential = TMDBCredential(raw) else { return }
        keyTask?.cancel()
        keyStatus = .checking
        let probe = TMDBClient(credential: credential, country: country)
        keyTask = Task { [weak self] in
            do {
                try await probe.verify()
                let saved = await Task.detached(priority: .userInitiated) { Keychain.save(credential.value) }.value
                guard let self, !Task.isCancelled else { return }
                if !saved { self.host?.log.error("Could not save the TMDB key to the Keychain") }
                self.adopt(credential, status: .valid)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.keyStatus = .invalid(Self.describe(error))
            }
        }
    }

    func removeKey() {
        keyTask?.cancel()
        keyTask = Task.detached(priority: .userInitiated) { Keychain.delete() }
        adopt(nil, status: .missing)
    }

    private func adopt(_ credential: TMDBCredential?, status: KeyStatus) {
        let changed = credential != self.credential
        self.credential = credential
        keyStatus = status
        guard changed else { return }
        resetLists()
        loadVisible()
    }

    private func resetLists() {
        feedTasks.values.forEach { $0.cancel() }
        feedTasks = [:]
        feeds = [:]
        details = [:]
        path = []
    }

    private static func describe(_ error: Error) -> String {
        if let error = error as? TMDBError { return error.errorDescription ?? "TMDB failed" }
        if (error as? URLError)?.code == .notConnectedToInternet { return "You're offline" }
        return "Couldn't reach TMDB"
    }
}
