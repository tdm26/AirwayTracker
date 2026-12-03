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

    @State private var displayName: String = ""
    @StateObject private var flightFetcher = FlightFetcher()

    @State private var isLoadingMETAR = false
    @State private var temperature: String?
    @State private var feelsLike: String?
    @State private var skyCondition: String?
    @State private var wind: String?
    @State private var visibility: String?
    @State private var pressure: String?

    @State private var showPlane = true
    @State private var planeRefreshID = UUID()

    var body: some View {
        NavigationView {
            ZStack {

                // Background
                LinearGradient(
                    gradient: Gradient(colors: [.black, .blue.opacity(0.7)]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {

                    // ✅ Best place to track scrolling: very top of scroll content
                    GeometryReader { geo in
                        Color.clear
                            .preference(
                                key: ScrollOffsetPreferenceKey.self,
                                value: geo.frame(in: .named("scroll")).minY
                            )
                    }
                    .frame(height: 0)

                    VStack(alignment: .leading, spacing: 24) {

                        // ✈️ Plane header (only shows near top)
                        if showPlane {
                            TakeoffAirplaneView()
                                .id(planeRefreshID)
                                .frame(height: 10)
                                .frame(maxWidth: .infinity)
                                .offset(y: 114)
                                .transition(.opacity)
                        }

                        // Greeting
                        VStack(alignment: .leading, spacing: 1) {
                            Divider()
                                .frame(width: 215)
                                .background(Color.white.opacity(0.8))
                                .padding(.horizontal)

                            Text("Hello, \(displayName)")
                                .font(.title)
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .padding(.horizontal)
                        }

                       
                        

                        // Quick Access
                        Text("Quick Access")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {

                                NavigationLink(destination: MapairplaneView()) {
                                    FeatureCardView(
                                        title: "Track Aircraft",
                                        subtitle: "Live radar map",
                                        icon: "map",
                                        color: .blue
                                    )
                                }

                                NavigationLink(destination: BagTagView()) {
                                    FeatureCardView(
                                        title: "Bag Tag",
                                        subtitle: "Scan & View",
                                        icon: "barcode.viewfinder",
                                        color: .green
                                    )
                                }

                                NavigationLink(destination: FlashcardsView()) {
                                    FeatureCardView(
                                        title: "Flash Card",
                                        subtitle: "Quiz & Test",
                                        icon: "book.closed",
                                        color: .red
                                    )
                                }
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal)
                        }

                        // Recent Airports
                        Text("Recent Airports")
                            .foregroundColor(.white)
                            .font(.headline)
                            .padding(.horizontal)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                NavigationLink(destination: FlightListView()) {
                                    AirportCardView(
                                        code: "BGR",
                                        city: "Bangor Today",
                                        arrivals: flightFetcher.todayAAArrivals.count,
                                        departures: flightFetcher.todayAADepartures.count
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal)
                        }

                        // Weather Panel
                        WeatherPView(
                            isLoading: $isLoadingMETAR,
                            temperature: temperature,
                            feelsLike: feelsLike,
                            skyCondition: skyCondition,
                            wind: wind,
                            visibility: visibility,
                            pressure: pressure
                        )

                        Spacer(minLength: 20)
                    }
                    .padding(.top, 20)
                    .onAppear {
                        loadUserName()
                        fetchMETARForBGR()
                        flightFetcher.fetchBGR()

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
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: ProfileView(isLoggedIn: $isLoggedIn)) {
                        Image(systemName: "person.crop.circle")
                            .font(.title)
                            .foregroundColor(.white)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - User Information
    func loadUserName() {
        if let user = Auth.auth().currentUser {
            if let name = user.displayName {
                displayName = name
            } else if let email = user.email {
                displayName = String(email.split(separator: "@").first ?? "")
            } else {
                displayName = "Traveler"
            }
        }
    }

    // MARK: - METAR Fetch
    func fetchMETARForBGR() {
        isLoadingMETAR = true
        let url = URL(string: "https://aviationweather.gov/api/data/metar?ids=KBGR&format=json")!

        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                isLoadingMETAR = false
                guard let data = data, error == nil else {
                    print("METAR fetch failed:", error?.localizedDescription ?? "Unknown error")
                    return
                }

                do {
                    if let decoded = try JSONSerialization.jsonObject(with: data, options: []) as? [[String: Any]],
                       let metar = decoded.first {

                        if let tempC = metar["temp"] as? Double {
                            temperature = String(format: "%.1f°F", tempC * 9/5 + 32)
                        }

                        if let wx = metar["wxString"] as? String {
                            skyCondition = wx
                        } else if let cloudArray = metar["clouds"] as? [[String: Any]],
                                  let firstLayer = cloudArray.first,
                                  let cover = firstLayer["cover"] as? String,
                                  let base = firstLayer["base"] as? Int {
                            skyCondition = "\(cover) clouds @ \(base) ft"
                        } else {
                            skyCondition = "Clear"
                        }

                        if let wdir = metar["wdir"] as? Int,
                           let wspd = metar["wspd"] as? Int {
                            wind = "\(wdir)° at \(wspd) kt"
                        }

                        if let vis = metar["visib"] as? String {
                            visibility = vis
                        }

                        if let altim = metar["altim"] as? Double {
                            pressure = String(format: "%.2f hPa", altim)
                        }

                    } else {
                        print("METAR decoding failed")
                    }
                } catch {
                    print("Decoding error:", error)
                }
            }
        }.resume()
    }
}

// MARK: - Feature Card View

struct FeatureCardView: View {
    var title: String
    var subtitle: String
    var icon: String
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.3))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundColor(.black)
            }
            Text(title)
                .font(.headline)
                .foregroundColor(.black)
            Text(subtitle)
                .font(.caption)
                .foregroundColor(.black.opacity(0.7))
        }
        .padding()
        .frame(width: 150, height: 110)
        .background(Color.white.opacity(0.1).background(.ultraThinMaterial))
        .cornerRadius(16)
        .shadow(color: color.opacity(0.4), radius: 10, x: 0, y: 5)
    }
}

// MARK: - Preview

struct HomeView_Previews: PreviewProvider {
    static var previews: some View {
        HomeView(isLoggedIn: .constant(true))
    }
}
