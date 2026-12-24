import XCTest
@testable import AppLogic

final class RampWeatherLogicTests: XCTestCase {

    // MARK: Formulas (values from the NWS wind chill and heat index charts)

    func testWindChillMatchesNWSChart() throws {
        XCTAssertEqual(try XCTUnwrap(RampWeatherLogic.windChillF(temperatureF: 0, windMph: 15)), -19, accuracy: 0.6)
        XCTAssertEqual(try XCTUnwrap(RampWeatherLogic.windChillF(temperatureF: 20, windMph: 10)), 9, accuracy: 0.6)
        XCTAssertNil(RampWeatherLogic.windChillF(temperatureF: 60, windMph: 20))
        XCTAssertNil(RampWeatherLogic.windChillF(temperatureF: 10, windMph: 0))
    }

    func testVisibilityText() {
        XCTAssertEqual(RampWeatherLogic.visibilityMiles("10+"), 10)
        XCTAssertEqual(RampWeatherLogic.visibilityMiles("1 1/2"), 1.5)
        XCTAssertEqual(RampWeatherLogic.visibilityMiles("M1/4"), 0.25)
        XCTAssertEqual(RampWeatherLogic.visibilityMiles("0.5"), 0.5)
        XCTAssertNil(RampWeatherLogic.visibilityMiles(""))
        XCTAssertNil(RampWeatherLogic.visibilityMiles(nil))
    }

    // MARK: Advisories

    private func kinds(_ input: RampWeatherInput) -> [RampAdvisory.Kind] {
        RampWeatherLogic.advisories(for: input).map(\.kind)
    }

    func testNiceDayHasNone() {
        XCTAssertEqual(kinds(.init(temperatureF: 65, dewpointF: 45, windMph: 8, visibilityMiles: 10)), [])
        XCTAssertEqual(kinds(.init()), [])
    }

    func testDangerousColdAtThirtyMinuteFrostbite() {
        let list = RampWeatherLogic.advisories(for: .init(temperatureF: 0, dewpointF: -10, windMph: 16))
        XCTAssertEqual(list.first?.kind, .cold)
        XCTAssertEqual(list.first?.level, .danger)
    }

    func testLightningComesFirstAndNearbyIsNamed() {
        let list = RampWeatherLogic.advisories(for: .init(
            temperatureF: 75, dewpointF: 70, windMph: 20, gustMph: 45, weatherCodes: "VCTS -RA"))
        XCTAssertEqual(list.map(\.kind), [.lightning, .wind])
        XCTAssertEqual(list.first?.title, "Thunderstorm nearby")
    }

    func testFreezingRainBeatsSnowAndFrost() {
        let list = RampWeatherLogic.advisories(for: .init(temperatureF: 31, dewpointF: 30, windMph: 2, weatherCodes: "-FZRA SN"))
        XCTAssertEqual(list.filter { $0.kind == .ice }.map(\.title), ["Freezing rain"])
    }

    // MARK: NWS parsing

    private let hourly = Data("""
    {"properties":{"periods":[
     {"startTime":"2026-12-24T04:00:00-05:00","endTime":"2026-12-24T05:00:00-05:00","temperature":5,"temperatureUnit":"F",
      "probabilityOfPrecipitation":{"unitCode":"wmoUnit:percent","value":10},"windSpeed":"15 mph","shortForecast":"Cloudy"},
     {"startTime":"2026-12-24T05:00:00-05:00","endTime":"2026-12-24T06:00:00-05:00","temperature":8,"temperatureUnit":"F",
      "probabilityOfPrecipitation":{"value":60},"windSpeed":"5 to 20 mph","shortForecast":"Snow Likely"},
     {"startTime":"2026-12-24T12:00:00-05:00","endTime":"2026-12-24T13:00:00-05:00","temperature":25,"temperatureUnit":"F",
      "probabilityOfPrecipitation":{"value":null},"windSpeed":"40 mph","shortForecast":"Sunny"}
    ]}}
    """.utf8)

    func testShiftOutlookOnlyLooksAtTheShift() throws {
        let hours = NWSParser.hours(from: hourly)
        XCTAssertEqual(hours.map(\.windMph), [15, 20, 40])
        XCTAssertEqual(hours.map(\.precipitationChance), [10, 60, 0])
        let window = DateInterval(start: hours[0].start.addingTimeInterval(600), end: hours[1].end)
        let outlook = try XCTUnwrap(RampShiftOutlook(hours: hours, window: window))
        XCTAssertEqual(outlook.windiest.windMph, 20)
        XCTAssertEqual(outlook.coldest.temperatureF, 5)
        XCTAssertEqual(outlook.firstWet?.summary, "Snow Likely")
        XCTAssertNil(RampShiftOutlook(hours: hours, window: DateInterval(start: .distantPast, duration: 60)))
    }

    func testAlertsDropExpiredAndRepeatsAndSortBySeverity() throws {
        let json = Data("""
        {"features":[
         {"properties":{"id":"a","event":"Wind Advisory","severity":"Moderate","ends":"2026-12-24T20:00:00-05:00"}},
         {"properties":{"id":"b","event":"Winter Storm Warning","severity":"Severe","ends":null,"expires":"2026-12-24T20:00:00-05:00"}},
         {"properties":{"id":"c","event":"Winter Storm Warning","severity":"Severe","ends":"2026-12-24T21:00:00-05:00"}},
         {"properties":{"id":"d","event":"Flood Watch","severity":"Severe","ends":"2026-12-20T21:00:00-05:00"}}
        ]}
        """.utf8)
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-24T12:00:00-05:00"))
        XCTAssertEqual(NWSParser.alerts(from: json, now: now).map(\.event), ["Winter Storm Warning", "Wind Advisory"])
        XCTAssertEqual(NWSParser.alerts(from: Data("oops".utf8)), [])
    }
}
