//
//  TmdbDroplet.swift
//  Tmdb
//
//  Cinema: what's playing in your country, on Droppy's shelf.
//
//  The droplet owns the model. Surfaces are thin views over it, so the shelf
//  and the browser show the same titles without either one fetching
//  anything of its own.
//

import Combine
import DroppyKit
import Foundation
import SwiftUI

// MARK: - Principal

/// The class Droppy's loader instantiates, named in the bundle's
/// `NSPrincipalClass`. Keep it empty: it runs before the host is ready.
@objc(TmdbPrincipal)
public final class TmdbPrincipal: NSObject, DropletPrincipal {
    public override init() { super.init() }

    @MainActor public func makeDroplet() -> AnyObject { TmdbDroplet() }
}

// MARK: - Load state

/// Where a fetch has got to. One value drives every surface's empty state,
/// so "no key yet" and "TMDB is down" do not both render as an empty shelf.
enum LoadStatus: Equatable {
    case idle
    case loading
    case loaded
    case empty
    case unconfigured
    case failed(String)

    var isLoading: Bool { self == .loading }

    /// Short line for a surface with room for one.
    var message: String? {
        switch self {
        case .idle, .loading, .loaded: nil
        case .empty: "Nothing playing right now"
        case .unconfigured: "Add a TMDB key in settings"
        case .failed(let text): text
        }
    }
}

// MARK: - Droplet

/// Cinema.
@MainActor
public final class TmdbDroplet: NSObject, ObservableObject, Droplet {
    /// Must equal `DroppyDropletID` in the bundle's Info.plist and `id` in
    /// droplet.json. The loader refuses the bundle if the three disagree.
    public nonisolated static let id: DropletID = "tmdb"

    /// How many posters the shelf keeps in memory for its wall.
    static let posterCount = 6

    /// How often the list is re-read. Slow on purpose: theatrical releases
    /// move over days, not minutes, and the widget redraws far more often
    /// than the data changes.
    private static let refreshIntervalMinutes = 60

    private var host: DropletHost?

    /// The API client. Held here rather than made per view: the views are
    /// rebuilt on every host broadcast, and a client per view would throw
    /// the URL session away each time.
    let client = TMDBClient()

    // MARK: Published state

    /// What the shelf shows: a taste of every section — top trending, top
    /// in theatres, top digital — so one glance covers the whole moment.
    @Published private(set) var shelfMix: [TMDBItem] = []
    @Published private(set) var status: LoadStatus = .idle
    @Published private(set) var lastLoaded: Date?

    /// Result of the settings pane's Test button.
    @Published private(set) var credentialCheck: LoadStatus = .idle

    /// What the shelf poster wall should open when tapped.
    @Published var pendingDetail: TMDBItem?

    // MARK: Private

    private var refreshTask: Task<Void, Never>?
    private var refreshTimer: AnyCancellable?
    private var preferencesObserver: AnyCancellable?

    // MARK: Lifecycle

    public func activate(host: DropletHost) throws {
        self.host = host
        applyPreferences()

        // The host fires this for this droplet's own keys only, so anything
        // the user changes in the settings pane lands here.
        preferencesObserver = host.preferences.didChange
            .sink { [weak self] _ in
                guard let self else { return }
                let changed = self.applyPreferences()
                self.startRefreshTimer()
                // Only a change that alters the request is worth a round trip.
                if changed { self.refresh() }
            }

        startRefreshTimer()
        refresh()

        host.log.info("Cinema activated for \(region.name)")
    }

    public func deactivate() {
        // Everything activate() started is torn down here. Swift cannot
        // unload code, so a task or timer left running keeps running until
        // Droppy relaunches.
        refreshTask?.cancel()
        refreshTask = nil
        refreshTimer?.cancel()
        refreshTimer = nil
        preferencesObserver?.cancel()
        preferencesObserver = nil
        host = nil
    }

    // MARK: Preferences

    /// The settings that change what gets fetched.
    ///
    /// The host fires `didChange` for every key, including the API-key
    /// field, which writes on each keystroke. Without this, typing a
    /// 32-character key would fire 32 TMDB requests, 31 of them with a
    /// truncated credential.
    private struct FetchConfiguration: Equatable {
        let credential: String
        let region: String
    }

    private var lastApplied: FetchConfiguration?

    /// Re-reads every setting into the client, and reports whether anything
    /// that changes the request changed.
    @discardableResult
    private func applyPreferences() -> Bool {
        client.configure(credential: credential, language: "en-US")

        let snapshot = FetchConfiguration(credential: rawCredential, region: region.code)
        let changed = snapshot != lastApplied
        lastApplied = snapshot

        if !client.isConfigured {
            status = .unconfigured
            shelfMix = []
        }
        return changed
    }

    /// The stored credential, or `nil` when the user has not entered one.
    var credential: TMDBCredential? {
        TMDBCredential(raw: rawCredential)
    }

    /// The stored credential as typed.
    var rawCredential: String {
        host?.preferences.value(forKey: "credential", default: "") ?? ""
    }

    /// The country whose theatrical list the shelf shows.
    var region: TMDBRegion {
        let code = host?.preferences.value(forKey: "region", default: TMDBRegion.default.code)
        return TMDBRegion.named(code ?? "") ?? .default
    }

    // MARK: Refreshing

    private func startRefreshTimer() {
        refreshTimer?.cancel()
        guard client.isConfigured else {
            refreshTimer = nil
            return
        }
        refreshTimer = Timer.publish(
            every: TimeInterval(Self.refreshIntervalMinutes * 60),
            on: .main,
            in: .common
        )
        .autoconnect()
        .sink { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        refreshTask?.cancel()
        guard client.isConfigured else {
            status = .unconfigured
            shelfMix = []
            return
        }
        status = .loading
        let region = self.region
        refreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                async let trending = self.client.trending(.movie)
                async let inTheatres = self.client.nowPlaying(region: region)
                async let digital = self.client.latestDigital(.movie, region: region)
                let (t, n, d) = try await (trending, inTheatres, digital)
                guard !Task.isCancelled else { return }

                // Top of each list, deduped, trending first: the hottest
                // thing out, then what is in theatres, then fresh digital.
                var seen = Set<Int>()
                var mix: [TMDBItem] = []
                for item in t.prefix(3) + n.prefix(2) + d.prefix(2) {
                    if seen.insert(item.id).inserted { mix.append(item) }
                }
                self.shelfMix = Array(mix.prefix(Self.posterCount))
                self.status = mix.isEmpty ? .empty : .loaded
                self.lastLoaded = Date()
            } catch {
                guard !Task.isCancelled else { return }
                self.status = .failed((error as? TMDBError)?.errorDescription ?? "Could not reach TMDB")
            }
        }
    }

    // MARK: Browse

    /// Presents the browse browser on the expanded shelf, optionally with a
    /// detail already queued (a shelf poster tap).
    func presentBrowse(detail: TMDBItem? = nil) {
        pendingDetail = detail
        host?.notchSurface.presentExpandedSurface(
            ExpandedSurfacePresentationRequest(surfaceID: "browse")
        )
    }

    // MARK: Settings — Test button

    func testCredential() {
        guard client.isConfigured else {
            credentialCheck = .unconfigured
            return
        }
        credentialCheck = .loading
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.client.verifyCredential()
                self.credentialCheck = .loaded
            } catch {
                self.credentialCheck = .failed((error as? TMDBError)?.errorDescription ?? "Could not reach TMDB")
            }
        }
    }

    func resetCredentialCheck() {
        credentialCheck = .idle
    }
}

// MARK: - Settings bindings

/// Two-way bindings for the settings pane. Every write goes through
/// `DropletPreferencesService`, which namespaces it to `droplet.tmdb.*` and
/// fires `didChange`, which is what reloads the shelf.
extension TmdbDroplet {
    var credentialBinding: Binding<String> {
        Binding(
            get: { self.rawCredential },
            set: { newValue in
                self.host?.preferences.setValue(
                    newValue.trimmingCharacters(in: .whitespacesAndNewlines),
                    forKey: "credential"
                )
                self.resetCredentialCheck()
            }
        )
    }

    var regionBinding: Binding<TMDBRegion> {
        Binding(
            get: { self.region },
            set: { self.host?.preferences.setValue($0.code, forKey: "region") }
        )
    }
}
