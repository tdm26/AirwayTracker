//
//  FlightShareSheet.swift
//  Airwaytracker
//
//  "Share flight": a card image of the flight plus a link that always shows
//  its live status (FlightAware works for anyone, no app needed).
//

import SwiftUI
import UIKit

/// Everything the share card and message need. Built from a board row,
/// a tracked flight, or a favorite.
struct FlightShareInfo: Identifiable {
    var id: String { "\(airlineCode)\(flightNumber)-\(isArrival)" }

    var airlineCode: String          // "AA"
    var flightNumber: String         // "5891"
    var city: String                 // "Philadelphia, PA"
    var originCode: String           // "PHL"
    var destinationCode: String      // "BGR"
    var isArrival: Bool
    var scheduledTime: String        // "11:13P"
    var status: String
    var progress: Double
    var eta: Date?
    var gate: String?
    var aircraftType: String?
    var tailNumber: String?
    var date: Date

    var marketingCode: String { AirlineCodes.marketing(for: airlineCode) }
    var displayFlightNumber: String { "\(marketingCode) \(flightNumber)" }

    /// Public live-status page for the flight.
    var liveStatusURL: URL {
        URL(string: "https://flightaware.com/live/flight/\(marketingCode)\(flightNumber)")
            ?? URL(string: "https://flightaware.com")!
    }

    var routeText: String { "\(originCode) → \(destinationCode)" }

    var shareMessage: String {
        var lines: [String] = []
        let direction = isArrival ? "arriving in Bangor from \(city)" : "leaving Bangor for \(city)"
        lines.append("✈️ \(displayFlightNumber) \(direction)")
        var detail = "Scheduled \(scheduledTime)"
        if let eta {
            detail += " · \(isArrival ? "ETA" : "ETD") \(Self.timeFormatter.string(from: eta))"
        }
        lines.append(detail)
        if !status.isEmpty { lines.append("Status: \(status)") }
        if let gate { lines.append("Gate \(gate)") }
        lines.append("Live status: \(liveStatusURL.absoluteString)")
        return lines.joined(separator: "\n")
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm a"
        return f
    }()
}

extension FlightShareInfo {
    init(record: TrackedFlightRecord) {
        self.init(
            airlineCode: record.airlineCode,
            flightNumber: record.flightNumber,
            city: record.city,
            originCode: record.originCode,
            destinationCode: record.destinationCode,
            isArrival: record.isArrival,
            scheduledTime: record.scheduledTime,
            status: record.status,
            progress: record.progress,
            eta: record.eta,
            gate: record.gate,
            aircraftType: record.aircraftType,
            tailNumber: record.tailNumber,
            date: record.flightDate
        )
    }

    init(favorite: FavoriteFlight, today: FavoriteBoardStatus?) {
        let other = LogbookAirports.code(forBoardCity: favorite.city) ?? "—"
        self.init(
            airlineCode: favorite.airlineCode,
            flightNumber: favorite.flightNumber,
            city: favorite.city,
            originCode: favorite.isArrival ? other : "BGR",
            destinationCode: favorite.isArrival ? "BGR" : other,
            isArrival: favorite.isArrival,
            scheduledTime: today?.time ?? favorite.usualTime,
            status: today?.status ?? "",
            progress: 0,
            eta: nil,
            gate: today?.gate,
            aircraftType: nil,
            tailNumber: nil,
            date: today?.date ?? Date()
        )
    }
}

// MARK: - Sheet

struct FlightShareSheet: View {
    let info: FlightShareInfo

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var cardImage: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    FlightShareCardView(info: info)
                        .frame(width: 340)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                        .padding(.top, 8)

                    VStack(spacing: 12) {
                        if let cardImage {
                            ShareLink(
                                item: Image(uiImage: cardImage),
                                message: Text(info.shareMessage),
                                preview: SharePreview(info.displayFlightNumber, image: Image(uiImage: cardImage))
                            ) {
                                Label("Share as Image", systemImage: "photo")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            ProgressView()
                        }

                        ShareLink(
                            item: info.liveStatusURL,
                            subject: Text(info.displayFlightNumber),
                            message: Text(info.shareMessage)
                        ) {
                            Label("Share Live Status Link", systemImage: "link")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            UIPasteboard.general.string = info.shareMessage
                        } label: {
                            Label("Copy Text", systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                    .padding(.horizontal)

                    Text("The link opens the flight's live status page, so whoever you send it to can follow it without the app.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.bottom, 24)
            }
            .navigationTitle("Share Flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: renderImage)
        }
        .presentationDetents([.large])
    }

    @MainActor
    private func renderImage() {
        let renderer = ImageRenderer(content: FlightShareCardView(info: info).frame(width: 340))
        renderer.scale = max(displayScale, 3)
        cardImage = renderer.uiImage
    }
}

// MARK: - Card

/// The picture that gets shared. Fixed colors so it looks the same in
/// light and dark mode and in any messaging app.
struct FlightShareCardView: View {
    let info: FlightShareInfo

    private let accent = Color(red: 0.38, green: 0.64, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Airwaytracker", systemImage: "airplane")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text(info.date.formatted(.dateTime.month(.abbreviated).day().weekday(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(info.displayFlightNumber)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(info.isArrival ? "From \(info.city)" : "To \(info.city)")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }

            HStack(alignment: .center) {
                airport(info.originCode)
                Spacer()
                ZStack {
                    Capsule().fill(.white.opacity(0.18)).frame(height: 4)
                    GeometryReader { geo in
                        Capsule().fill(accent)
                            .frame(width: geo.size.width * min(max(info.progress, 0), 1), height: 4)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 4)
                    Image(systemName: "airplane")
                        .font(.title3)
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                Spacer()
                airport(info.destinationCode)
            }

            HStack(spacing: 18) {
                fact("Scheduled", info.scheduledTime)
                if let eta = info.eta {
                    fact(info.isArrival ? "ETA" : "ETD", FlightShareInfo.timeFormatter.string(from: eta))
                }
                if let gate = info.gate { fact("Gate", gate) }
                if let type = info.aircraftType { fact("Aircraft", type) }
            }

            if !info.status.isEmpty {
                Text(info.status.uppercased())
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(statusColor.opacity(0.22), in: Capsule())
                    .foregroundStyle(statusColor)
            }

            Text("Live: flightaware.com/live/flight/\(info.marketingCode)\(info.flightNumber)")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [Color(red: 0.02, green: 0.05, blue: 0.13), Color(red: 0.04, green: 0.17, blue: 0.36)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private var statusColor: Color {
        let s = info.status.uppercased()
        if s.contains("CANCEL") { return Color(red: 1.0, green: 0.42, blue: 0.42) }
        if s.contains("DELAY") { return Color(red: 1.0, green: 0.72, blue: 0.28) }
        if s.contains("LANDED") || s.contains("ARRIVED") || s.contains("DEPARTED") {
            return Color(red: 0.30, green: 0.82, blue: 0.55)
        }
        return accent
    }

    private func airport(_ code: String) -> some View {
        Text(code)
            .font(.system(size: 24, weight: .bold, design: .monospaced))
            .foregroundStyle(.white)
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(localizing: title)
                .textCase(.uppercase)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
        }
    }
}
