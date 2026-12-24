//
//  DataSourcesView.swift
//  Airwaytracker
//
//  Credits for the free data the app is built on. adsb.fi, adsb.lol (ODbL)
//  and the Mictronics aircraft database (ODC-By) require a visible credit,
//  so keep this screen reachable, and update it when a source changes.
//

import SwiftUI

struct DataSourcesView: View {
    private struct Source: Identifiable {
        let name: String
        let use: LocalizedStringKey
        let license: LocalizedStringKey
        let link: String
        var id: String { name }
    }

    private var sources: [Source] {
        var list: [Source] = []
        if RadarFeed.allowed(isPaidApp: PaidTier.isEnabled).contains(.adsbFi) {
            list.append(Source(name: "adsb.fi", use: "Live aircraft positions", license: "Free for personal, non-commercial use", link: "https://adsb.fi"))
        }
        list += [
            Source(name: "adsb.lol", use: "Live aircraft positions and flight paths", license: "Open Database License (ODbL)", link: "https://www.adsb.lol"),
            Source(name: "Mictronics aircraft database", use: "Aircraft types, tail numbers and build years", license: "Open Data Commons Attribution License", link: "https://github.com/Mictronics/aircraft-database"),
            Source(name: "Virtual Radar Server", use: "Flight routes and airline names", license: "Public domain (CC0)", link: "https://github.com/vradarserver/standing-data"),
            Source(name: "adsbdb", use: "Backup for routes and tail numbers", license: "Free public service", link: "https://www.adsbdb.com"),
            Source(name: "US Bureau of Transportation Statistics", use: "How often each flight is on time", license: "Public domain", link: "https://www.transtats.bts.gov"),
            Source(name: "Planespotters.net", use: "Aircraft photos", license: "Photos © their photographers", link: "https://www.planespotters.net"),
            Source(name: "NOAA Aviation Weather Center", use: "Airport weather", license: "Public domain", link: "https://aviationweather.gov")
        ]
        return list
    }

    var body: some View {
        List {
            Section {
                ForEach(sources) { source in
                    if let url = URL(string: source.link) {
                        Link(destination: url) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.name).font(.headline)
                                Text(source.use).font(.subheadline).foregroundStyle(.secondary)
                                Text(source.license).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                        .foregroundStyle(.primary)
                    }
                }
            } footer: {
                Text("Live positions come from volunteers with radio receivers. Thank you to everyone who runs one.")
            }
        }
        .navigationTitle("Data Sources")
        .navigationBarTitleDisplayMode(.inline)
    }
}
