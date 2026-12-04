//
//  SettingsPane.swift
//  Theatre
//
//  Theatre's page in Droppy's Settings: which country's theatres, and the
//  TMDB key.
//

import DroppyKit
import SwiftUI

extension TheatreDroplet: SettingsPaneProviding {
    public func makeSettingsPane(context: SettingsPaneContext) -> AnyView {
        AnyView(TheatreSettings(droplet: self))
    }

    public var settingsSearchEntries: [SettingsSearchEntry] {
        [
            SettingsSearchEntry(title: "Country", keywords: ["region", "theatres", "cinema", "location"]),
            SettingsSearchEntry(title: "City", keywords: ["district", "bookmyshow", "book", "tickets", "cinemas"]),
            SettingsSearchEntry(title: "TMDB key", keywords: ["api", "key", "token", "tmdb"])
        ]
    }
}

/// One choice in the country pop-up: this Mac's region, or a country.
private enum CountryChoice: Hashable {
    case automatic
    case country(Country)

    static var all: [CountryChoice] {
        [.automatic] + Country.all.map(CountryChoice.country)
    }

    var title: String {
        switch self {
        case .automatic:
            let system = Country.system
            return "Automatic (\(system.flag) \(system.name))"
        case .country(let country):
            return "\(country.flag) \(country.name)"
        }
    }

    var icon: String {
        switch self {
        case .automatic: "location"
        case .country: "mappin.and.ellipse"
        }
    }
}

/// One choice in the city pop-up.
private enum CityChoice: Hashable {
    case unset
    case city(City)

    var title: String {
        switch self {
        case .unset: "Not set"
        case .city(let city): city.name
        }
    }

    var icon: String {
        switch self {
        case .unset: "questionmark.circle"
        case .city: "building.2"
        }
    }
}

private struct TheatreSettings: View {
    @ObservedObject var droplet: TheatreDroplet
    @State private var draft = ""
    @State private var isConfirmingRemoval = false

    private var choice: CountryChoice {
        droplet.followsSystemCountry ? .automatic : .country(droplet.country)
    }

    var body: some View {
        DropletSettingsPane {
            DropletSettingsCard {
                settingsUnifiedPickerRow(
                    title: "Country",
                    subtitle: "Theatre lists what this country's cinemas show.",
                    options: CountryChoice.all,
                    groupPosition: .only,
                    isSelected: { $0 == choice },
                    action: { selected in
                        switch selected {
                        case .automatic: droplet.setCountry(nil)
                        case .country(let country): droplet.setCountry(country)
                        }
                    }
                ) { option, isSelected, isEnabled in
                    settingsUnifiedSegmentLabel(icon: option.icon, title: option.title, isSelected: isSelected, isEnabled: isEnabled)
                }
                if droplet.sellsTicketsHere {
                    settingsUnifiedPickerRow(
                        title: "City",
                        subtitle: "Where the booking buttons open District and BookMyShow.",
                        options: [CityChoice.unset] + droplet.cities.map(CityChoice.city),
                        groupPosition: .bottom,
                        isSelected: { $0 == (droplet.city.map(CityChoice.city) ?? .unset) },
                        action: { selected in
                            switch selected {
                            case .unset: droplet.setCity(nil)
                            case .city(let city): droplet.setCity(city)
                            }
                        }
                    ) { option, isSelected, isEnabled in
                        settingsUnifiedSegmentLabel(icon: option.icon, title: option.title, isSelected: isSelected, isEnabled: isEnabled)
                    }
                    .task { await droplet.loadCities() }
                }
            }

            DropletSettingsSection {
                VStack(alignment: .leading, spacing: 2) {
                    settingsSectionHeader("TMDB")
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            } content: {
                DropletSettingsCard {
                    DropletStackedRow(
                        title: "API key",
                        infoTip: "A v3 API key or a v4 read access token. It is kept in your Keychain and only ever sent to TMDB."
                    ) {
                        HStack(spacing: DroppySpacing.sm) {
                            SecureField(
                                "API key",
                                text: $draft,
                                prompt: Text(droplet.credential == nil ? "Paste your key" : "Paste a new key")
                            )
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(save)
                            Button("Save", action: save)
                                .buttonStyle(.bordered)
                                .disabled(TMDBCredential(draft) == nil || droplet.keyStatus == .checking)
                        }
                    }
                    DropletControlRow(title: "Status") {
                        DropletValuePill(text: droplet.keyStatus.label)
                    }
                    if droplet.credential != nil {
                        DropletControlRow(title: "Remove key", infoTip: "Deletes the key from your Keychain.") {
                            Button("Remove", role: .destructive, action: confirmRemoval)
                                .buttonStyle(.bordered)
                                .disabled(isConfirmingRemoval)
                        }
                    }
                    DropletControlRow(title: "Get a free key", infoTip: "Sign in at themoviedb.org, then Settings, API.") {
                        Button("themoviedb.org") {
                            droplet.open(URL(string: "https://www.themoviedb.org/settings/api")!)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private func save() {
        guard TMDBCredential(draft) != nil else { return }
        droplet.saveKey(draft)
        draft = ""
    }

    private func confirmRemoval() {
        isConfirmingRemoval = true
        Task {
            let confirmed = await DropletConfirmationDialog.confirm(
                title: "Remove your TMDB key?",
                message: "Theatre stops listing films until you add a key again.",
                confirmTitle: "Remove",
                symbol: "key.slash",
                isDestructive: true
            )
            isConfirmingRemoval = false
            if confirmed { droplet.removeKey() }
        }
    }
}
