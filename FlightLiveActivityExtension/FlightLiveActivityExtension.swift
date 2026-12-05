//
//  FlightLiveActivityExtension.swift
//  FlightLiveActivityExtension
//
//  Created by CodeU on 1/22/26.
//

import WidgetKit
import SwiftUI

struct FlightWidgetEntry: TimelineEntry {
    let date: Date
    let flightNumber: String
    let route: String
    let status: String
    let detail: String
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> FlightWidgetEntry {
        FlightWidgetEntry(
            date: Date(),
            flightNumber: "AA 123",
            route: "BGR -> JFK",
            status: "On Time",
            detail: "Boarding 7:40 PM"
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (FlightWidgetEntry) -> ()) {
        let entry = FlightWidgetEntry(
            date: Date(),
            flightNumber: "AA 123",
            route: "BGR -> JFK",
            status: "On Time",
            detail: "Boarding 7:40 PM"
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> ()) {
        var entries: [FlightWidgetEntry] = []

        let currentDate = Date()
        for hourOffset in 0 ..< 5 {
            let entryDate = Calendar.current.date(byAdding: .hour, value: hourOffset, to: currentDate)!
            let entry = FlightWidgetEntry(
                date: entryDate,
                flightNumber: "AA 123",
                route: "BGR -> JFK",
                status: hourOffset == 0 ? "On Time" : "Tracking",
                detail: hourOffset == 0 ? "Boarding 7:40 PM" : "Updated \(entryDate.formatted(date: .omitted, time: .shortened))"
            )
            entries.append(entry)
        }

        let timeline = Timeline(entries: entries, policy: .atEnd)
        completion(timeline)
    }
}

struct FlightLiveActivityExtensionEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: Provider.Entry

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(entry.flightNumber) \(entry.status)")
        case .accessoryCircular:
            VStack(spacing: 2) {
                Text(shortRoute)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                Text(entry.date, style: .time)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.flightNumber)
                        .font(.headline)
                    Spacer()
                    Text(entry.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(entry.route)
                    .font(.subheadline)

                Text(entry.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.flightNumber)
                    .font(.headline)
                Text(entry.route)
                    .font(.subheadline)
                Text(entry.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var shortRoute: String {
        let compact = entry.route.replacingOccurrences(of: " -> ", with: "→")
        return String(compact.prefix(5))
    }
}

struct FlightLiveActivityExtension: Widget {
    let kind: String = "FlightLiveActivityExtension"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            // Lock Screen widgets on iOS 17+ show "Please adopt containerBackground"
            // instead of the widget unless a container background is set.
            FlightLiveActivityExtensionEntryView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Flight Tracker")
        .description("Track a flight from your Lock Screen.")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

@available(iOS 17.0, *)
#Preview(as: .accessoryRectangular) {
    FlightLiveActivityExtension()
} timeline: {
    FlightWidgetEntry(
        date: .now,
        flightNumber: "AA 123",
        route: "BGR -> JFK",
        status: "On Time",
        detail: "Boarding 7:40 PM"
    )
    FlightWidgetEntry(
        date: .now.addingTimeInterval(3600),
        flightNumber: "AA 123",
        route: "BGR -> JFK",
        status: "Tracking",
        detail: "Updated 8:40 PM"
    )
}
