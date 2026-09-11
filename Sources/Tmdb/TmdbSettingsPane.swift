//
//  TmdbSettingsPane.swift
//  Tmdb
//
//  The droplet's own page inside Droppy's Settings: API key and country.
//  Built from the SDK's settings components, so it matches every native
//  page including after Droppy's styling moves.
//

import DroppyKit
import SwiftUI

extension TmdbDroplet: SettingsPaneProviding {
    public func makeSettingsPane(context: SettingsPaneContext) -> AnyView {
        AnyView(TmdbSettingsView(droplet: self))
    }

    public var settingsSearchEntries: [SettingsSearchEntry] {
        [
            SettingsSearchEntry(title: "TMDB API key", keywords: ["tmdb", "api", "key", "credential"]),
            SettingsSearchEntry(title: "Country", keywords: ["tmdb", "country", "region"])
        ]
    }
}

private struct TmdbSettingsView: View {
    @ObservedObject var droplet: TmdbDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.lg) {
            DropletSettingsCard {
                DropletStackedRow(
                    title: "API key",
                    infoTip: "Free from themoviedb.org ▸ Settings ▸ API. Both a v3 API key and a v4 read access token work."
                ) {
                    HStack(spacing: DroppySpacing.sm) {
                        SecureField("TMDB v3 key or v4 token", text: droplet.credentialBinding)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                        Button("Test") { droplet.testCredential() }
                            .buttonStyle(DroppyQuietButtonStyle())
                            .disabled(droplet.credential == nil || droplet.credentialCheck == .loading)
                    }
                }
                DropletSettingsDivider()
                DropletControlRow(title: "Connection") {
                    connectionPill
                }
                DropletSettingsDivider()
                DropletControlRow(title: "Where to get one") {
                    Link("themoviedb.org", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                        .font(.system(size: 13))
                }
            }

            DropletSettingsCard {
                DropletStackedRow(
                    title: "Country",
                    infoTip: "Drives what's shown as playing in theatres. Seen on the shelf as the country next to the header."
                ) {
                    Picker("Country", selection: droplet.regionBinding) {
                        ForEach(TMDBRegion.all) { region in
                            Text(verbatim: "\(region.flag) \(region.name)").tag(region)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
            }
        }
    }

    @ViewBuilder
    private var connectionPill: some View {
        switch droplet.credentialCheck {
        case .idle:
            DropletValuePill(text: "Not tested")
        case .loading:
            DropletValuePill(text: "Testing…")
        case .loaded:
            DropletValuePill(text: "Works")
        case .unconfigured:
            DropletValuePill(text: "No key")
        case .empty:
            DropletValuePill(text: "Not tested")
        case .failed(let message):
            DropletValuePill(text: message)
        }
    }
}
