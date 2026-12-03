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
    @StateObject private var flightFetcher = FlightFetcher()
    @ObservedObject private var weather = WeatherService.shared
    @ObservedObject private var trackedStore = TrackedFlightsStore.shared

    @State private var showPlane = true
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

                    // Track scrolling at the very top of the scroll content
                    GeometryReader { geo in
                        Color.clear
                            .preference(
                                key: ScrollOffsetPreferenceKey.self,
                                value: geo.frame(in: .named("scroll")).minY
                            )
                    }
                    .frame(height: 0)

                    VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {

                        // ✈️ Plane header (only shows near top)
                        if showPlane {
                            TakeoffAirplaneView()
                                .id(planeRefreshID)
                                .frame(height: 10)
                                .frame(maxWidth: .infinity)
                                .offset(y: 114)
                                .transition(.opacity)
                        }

                        greeting

                        // Quick Access
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("Quick Access", systemImage: "square.grid.2x2.fill")

                            LazyVGrid(columns: quickColumns, spacing: 12) {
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

                        // Airports
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("Airports", systemImage: "building.columns.fill")

                            NavigationLink(destination: FlightListView()) {
                                AirportCardView(
                                    code: "BGR",
                                    city: "Bangor · Today",
                                    arrivals: flightFetcher.todayAAArrivals.count,
                                    departures: flightFetcher.todayAADepartures.count
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        // Weather Panel
                        WeatherPView(service: weather)

                        Spacer(minLength: 20)
                    }
                    .padding(.horizontal, AppTheme.screenPadding)
                    .padding(.top, 20)
                    .onAppear {
                        loadUserName()
                        flightFetcher.fetchBGR()
                        trackedStore.start()

                        // 🔁 recreate airplane animation when returning to Home
                        planeRefreshID = UUID()
                    }
                }
                .coordinateSpace(name: "scroll")
                .onPreferenceChange(ScrollOffsetPreferenceKey.self) { value in
                    // When you scroll down, value becomes negative.
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showPlane = value > -20
                    }
                }
                .refreshable {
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
            .onDisappear { weather.stopAutoRefresh() }
            .onChange(of: scenePhase) {
                if scenePhase == .active {
                    Task { await weather.refresh() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)

            Text("Hello, \(displayName)")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.top, 8)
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
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                Text(subtitle)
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
