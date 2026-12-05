//
//  HomeView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/10/25.
import SwiftUI
import Foundation
import FirebaseAuth
import MapKit

// MARK: - Aviation Models

struct AviationResponse: Decodable {
    let data: [FlightInfo]
}

struct FlightInfo: Identifiable, Decodable {
    let flight: FlightData
    let airline: Airline
    let departure: AirportEvent
    let arrival: AirportEvent
    let flight_status: String
    let live: LiveData?

    var id: String {
        (flight.airline ?? airline.iata) + flight.flight_number
    }

    struct Airline: Decodable {
        let name: String
        let iata: String
    }

    struct AirportEvent: Decodable {
        let airport: String?
        let iata: String?
        let scheduled: String?
        let estimated: String?
        let actual: String?
    }

    struct FlightData: Decodable {
        let flight_number: String
        let airline: String?
    }

    struct LiveData: Decodable {
        let latitude: Double?
        let longitude: Double?
        let altitude: Double?
    }
}

struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - Home View

struct HomeView: View {
    @Binding var isLoggedIn: Bool

    @Environment(\.scenePhase) private var scenePhase

    @State private var displayName: String = ""
    @ObservedObject private var flightFetcher = FlightFetcher.shared
    @ObservedObject private var weather = WeatherService.shared
    @ObservedObject private var trackedStore = TrackedFlightsStore.shared
    @ObservedObject private var favoritesStore = FavoritesStore.shared
    @ObservedObject private var logbookStore = LogbookStore.shared
    @ObservedObject private var turnaroundStore = TurnaroundStore.shared

    @State private var planeRefreshID = UUID()

    private let quickColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {

                        // Only shows while there's no connection.
                        OfflineBanner(message: "You're offline. Showing the last saved flights and weather.")

                        // Greeting + takeoff animation, together in one card so the
                        // plane can never fly over the text again.
                        heroCard

                        // The flight board is what you open most, so it comes first.
                        NavigationLink(destination: FlightListView()) {
                            AirportCardView(
                                code: "BGR",
                                city: "Bangor International · Today",
                                arrivals: flightFetcher.todayAAArrivals.count,
                                departures: flightFetcher.todayAADepartures.count,
                                nextArrival: nextArrivalText
                            )
                        }
                        .buttonStyle(.plain)

                        // Search any flight in the world, not just BGR's.
                        NavigationLink(destination: FlightSearchView()) {
                            HStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(AppTheme.accent)
                                Text("Find any flight by number, tail or route")
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer(minLength: 0)
                            }
                            .glassCard(padding: 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        // FAA delays, de-icing and runway in use at BGR and its hubs.
                        AirportStatusCard()

                        // Starred flights and how they're doing today.
                        favoritesTodaySection

                        // Quick Access: a two-column grid, so every card fits on screen.
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("Quick Access", systemImage: "square.grid.2x2.fill")

                            LazyVGrid(columns: quickColumns, spacing: 12) {
                                NavigationLink(destination: MyShiftView()) {
                                    FeatureCardView(
                                        title: "My Shift",
                                        subtitle: "Only your arrivals",
                                        icon: "person.badge.clock.fill",
                                        color: Color(red: 0.95, green: 0.55, blue: 0.25)
                                    )
                                }

                                NavigationLink(destination: TurnaroundView()) {
                                    FeatureCardView(
                                        title: "Turnarounds",
                                        subtitle: turnaroundSubtitle,
                                        icon: "timer",
                                        color: Color(red: 0.20, green: 0.62, blue: 0.95)
                                    )
                                }

                                NavigationLink(destination: MapairplaneView()) {
                                    FeatureCardView(
                                        title: "Track Aircraft",
                                        subtitle: "Live radar map",
                                        icon: "map.fill",
                                        color: AppTheme.accent
                                    )
                                }

                                NavigationLink(destination: SharedFlightsView()) {
                                    FeatureCardView(
                                        title: "Shared Flights",
                                        subtitle: sharedFlightsSubtitle,
                                        icon: "person.2.wave.2.fill",
                                        color: Color(red: 0.62, green: 0.48, blue: 1.0)
                                    )
                                }

                                NavigationLink(destination: FavoritesView()) {
                                    FeatureCardView(
                                        title: "Favorites",
                                        subtitle: favoritesSubtitle,
                                        icon: "star.fill",
                                        color: AppTheme.warning
                                    )
                                }

                                NavigationLink(destination: LogbookView()) {
                                    FeatureCardView(
                                        title: "Logbook",
                                        subtitle: logbookSubtitle,
                                        icon: "book.pages.fill",
                                        color: Color(red: 0.25, green: 0.72, blue: 0.80)
                                    )
                                }

                                NavigationLink(destination: BagTagView()) {
                                    FeatureCardView(
                                        title: "Bag Tag",
                                        subtitle: "Scan & view",
                                        icon: "barcode.viewfinder",
                                        color: AppTheme.positive
                                    )
                                }

                                NavigationLink(destination: FlashcardsView()) {
                                    FeatureCardView(
                                        title: "Flash Cards",
                                        subtitle: "Quiz & test",
                                        icon: "book.closed.fill",
                                        color: AppTheme.danger
                                    )
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        // Weather Panel
                        WeatherPView(service: weather)

                        Spacer(minLength: 20)
                    }
                    .padding(.horizontal, AppTheme.screenPadding)
                    .padding(.top, 8)
                    .onAppear {
                        loadUserName()
                        flightFetcher.fetchBGRIfStale()
                        trackedStore.start()
                        favoritesStore.start()
                        logbookStore.start()
                        turnaroundStore.reload()

                        // 🔁 restart the airplane animation when returning to Home
                        planeRefreshID = UUID()
                    }
                }
                .refreshable {
                    await AirportDelayService.shared.refresh(force: true)
                    await weather.refresh(force: true)
                    await MainActor.run { flightFetcher.fetchBGR() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: ProfileView(isLoggedIn: $isLoggedIn)) {
                        Image(systemName: "person.crop.circle")
                            .font(.title2)
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Profile")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            // Keep weather live while Home is on screen.
            .onAppear { weather.startAutoRefresh() }
            // Keep each favorite's "today" status in step with the board.
            .onChange(of: flightFetcher.lastUpdated) { favoritesStore.ingest(flightFetcher) }
            .onChange(of: favoritesStore.favorites) { favoritesStore.ingest(flightFetcher) }
            .onDisappear { weather.stopAutoRefresh() }
            .onChange(of: scenePhase) {
                if scenePhase == .active {
                    Task { await weather.refresh() }
                    // Back from the background: the saved board is already on
                    // screen; fetch a fresh one behind it.
                    flightFetcher.fetchBGRIfStale(maxAge: 60)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Header

    private static let runwayHeight: CGFloat = 96

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(AppTheme.secondaryText)

                Text(greetingTitle)
                    .font(.title.weight(.bold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            // The runway strip the little plane lands on and takes off from.
            ZStack(alignment: .bottomLeading) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 1.5))
                    path.addLine(to: CGPoint(x: 1200, y: 1.5))
                }
                .stroke(
                    Color.white.opacity(0.22),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [14, 12])
                )
                .frame(height: 3)
                .padding(.horizontal, 18)
                .padding(.bottom, 14)

                TakeoffAirplaneView(
                    planeWidth: 112,
                    planeHeight: 77,
                    // Center of the plane, so its wheels sit on the runway line.
                    groundY: Self.runwayHeight - 14 - 38
                )
                .id(planeRefreshID)
            }
            .frame(height: Self.runwayHeight)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [AppTheme.accent.opacity(0.28), AppTheme.cardFill],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                .stroke(AppTheme.cardStroke, lineWidth: 1)
        )
        // Keeps the plane inside the card while it climbs away.
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
    }

    private var greetingTitle: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let part: String
        switch hour {
        case 5..<12: part = "Good morning"
        case 12..<17: part = "Good afternoon"
        default: part = "Good evening"
        }
        return displayName.isEmpty ? part : "\(part), \(displayName)"
    }

    // MARK: - Next arrival (BGR card)

    private static let boardTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mma"
        return f
    }()

    /// "AA 4420 from Washington, DC · 3:54P" for the next American arrival
    /// that hasn't landed yet.
    private var nextArrivalText: String? {
        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current

        func arrivalDate(_ flight: Flight) -> Date? {
            // A delay remark like "4:12P" wins over the scheduled time.
            let remark = flight.remarks.trimmingCharacters(in: .whitespaces).uppercased()
            let text = remark.contains(":") ? remark : flight.time.trimmingCharacters(in: .whitespaces).uppercased()
            guard let time = Self.boardTimeFormatter.date(from: text) else { return nil }
            let t = calendar.dateComponents([.hour, .minute], from: time)
            return calendar.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: flight.date)
        }

        let next = flightFetcher.todayAAArrivals
            .filter { flight in
                let r = flight.remarks.uppercased()
                guard !r.contains("LANDED"), !r.contains("ARRIVED"), !r.contains("CANCEL") else { return false }
                return (arrivalDate(flight) ?? .distantPast) > now.addingTimeInterval(-10 * 60)
            }
            .min { (arrivalDate($0) ?? .distantFuture) < (arrivalDate($1) ?? .distantFuture) }

        guard let next else { return nil }
        let city = next.city.components(separatedBy: " (").first ?? next.city
        return "AA \(next.flightNumber) from \(city) · \(next.time)"
    }

    private var sharedFlightsSubtitle: String {
        let mine = trackedStore.myFlights.count
        let friends = trackedStore.friendsFlights.count
        if mine == 0 && friends == 0 { return "Sync & share" }
        var parts: [String] = []
        if mine > 0 { parts.append("\(mine) yours") }
        if friends > 0 { parts.append("\(friends) friends'") }
        return parts.joined(separator: " · ")
    }

    private var favoritesSubtitle: String {
        let count = favoritesStore.favorites.count
        guard count > 0 else { return "Star flights" }
        let today = favoritesStore.todayStatus.count
        return today > 0 ? "\(today) flying today" : "\(count) saved"
    }

    private var turnaroundSubtitle: String {
        let running = turnaroundStore.active.count
        return running > 0 ? "\(running) running" : "Gate timers"
    }

    private var logbookSubtitle: String {
        let count = logbookStore.entries.count
        guard count > 0 else { return "Your flights" }
        let month = logbookStore.stats.thisMonth
        return month > 0 ? "\(month) this month" : "\(count) logged"
    }

    /// Up to three starred flights that are on today's board.
    @ViewBuilder
    private var favoritesTodaySection: some View {
        let today = Array(
            favoritesStore.favorites
                .filter { favoritesStore.todayStatus[$0.id] != nil }
                .prefix(3)
        )
        if !today.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Your Favorites Today", systemImage: "star.fill")

                NavigationLink(destination: FavoritesView()) {
                    VStack(spacing: 0) {
                        ForEach(today) { favorite in
                            let status = favoritesStore.todayStatus[favorite.id]
                                ?? FavoriteBoardStatus(time: favorite.usualTime, status: "", gate: nil, date: Date(), isCancelled: false)
                            HStack {
                                Image(systemName: favorite.isArrival ? "airplane.arrival" : "airplane.departure")
                                    .foregroundStyle(AppTheme.accent)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(favorite.displayFlightNumber)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                    Text(favorite.city)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(status.time)
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(AppTheme.primaryText)
                                StatusPill(
                                    text: status.status,
                                    color: status.isCancelled ? AppTheme.danger : AppTheme.accent
                                )
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .glassCard(padding: 12)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - User Information
    func loadUserName() {
        if let user = Auth.auth().currentUser {
            if let name = user.displayName, !name.isEmpty {
                displayName = name
            } else if let email = user.email {
                displayName = String(email.split(separator: "@").first ?? "")
            } else {
                displayName = "Traveler"
            }
        }
    }
}

// MARK: - Feature Card View

struct FeatureCardView: View {
    var title: String
    var subtitle: String
    var icon: String
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(localizing: title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(localizing: subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Preview

struct HomeView_Previews: PreviewProvider {
    static var previews: some View {
        HomeView(isLoggedIn: .constant(true))
    }
}
