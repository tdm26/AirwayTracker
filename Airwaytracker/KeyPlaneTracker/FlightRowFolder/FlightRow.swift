import Foundation
import SwiftUI
import ActivityKit
import CoreLocation

struct FlightRow: View {
    private struct LiveArrivalMetrics {
        let state: ArrivalFlightState
        let progress: Double
        let statusText: String
        let secondaryStatusText: String?
        let window: (start: Date, end: Date)?
        let phase: LiveArrivalPhase
        let confidence: EtaConfidence
        let reason: String
        let etaMinutes: Int?
        let distanceToDestinationNM: Double?
        /// Live input for the ramp arrival planner; nil when the live data
        /// can't be trusted for timing (stale, or still near the origin).
        var rampInput: RampLiveInput? = nil
    }

    private struct LiveEtaResult {
        let etaMinutes: Int?
        let confidence: EtaConfidence
        let phase: LiveArrivalPhase
        let reason: String
    }

    private struct TaxiEtaResult {
        let secondsRemaining: Double?
        let distanceMeters: Double
        let gateName: String?
        let confidence: EtaConfidence
        let reason: String
        let statusText: String
    }

    private enum EtaConfidence: String {
        case high
        case medium
        case low
        case stale
    }

    private enum LiveArrivalPhase: String {
        case stale
        case enroute
        case approach
        case finalApproach
        case landing
        case landed
    }

    private final class LiveArrivalSmoothingState: ObservableObject {
        private var activeTrackKey: String?
        private var lastProgress: Double?
        private var lastEtaMinutes: Int?
        private var lastTaxiEtaSeconds: Double?
        private var lastTaxiEtaChangeAt: Date?
        private(set) var rememberedRunway: (name: String, confirmed: Bool)?
        private var lastLogSignature: String?
        private var lastLogAt: Date?
        private var lastTaxiLogSignature: String?
        private var lastTaxiLogAt: Date?

        func smoothProgress(
            trackKey: String,
            newValue: Double,
            phase: LiveArrivalPhase,
            approachingDestination: Bool
        ) -> (value: Double, oldValue: Double?) {
            resetIfNeeded(trackKey: trackKey)

            let old = lastProgress
            let clamped = min(max(newValue, 0), 1)
            let smoothed: Double

            if let old,
               approachingDestination,
               (phase == .approach || phase == .finalApproach || phase == .landing),
               clamped < old {
                smoothed = max(old - 0.02, clamped)
            } else {
                smoothed = clamped
            }

            lastProgress = smoothed
            return (smoothed, old)
        }

        func smoothEta(
            trackKey: String,
            newEta: Int?,
            phase: LiveArrivalPhase,
            distanceToDestinationNM: Double
        ) -> Int? {
            resetIfNeeded(trackKey: trackKey)
            guard let newEta else {
                lastEtaMinutes = nil
                return nil
            }

            let smoothed: Int
            if let old = lastEtaMinutes,
               (phase == .finalApproach || distanceToDestinationNM <= 5),
               newEta > old {
                smoothed = min(newEta, old + 1)
            } else if let old = lastEtaMinutes,
                      (phase == .approach || distanceToDestinationNM <= 10),
                      newEta > old + 2 {
                smoothed = old + 2
            } else {
                smoothed = newEta
            }

            lastEtaMinutes = smoothed
            return smoothed
        }

        func smoothTaxiEta(
            trackKey: String,
            newSeconds: Double,
            trackerAge: TimeInterval,
            now: Date
        ) -> Double {
            resetIfNeeded(trackKey: trackKey)

            guard let oldSeconds = lastTaxiEtaSeconds else {
                lastTaxiEtaSeconds = newSeconds
                lastTaxiEtaChangeAt = now
                return newSeconds
            }

            var smoothed: Double
            if newSeconds < oldSeconds {
                smoothed = newSeconds
            } else {
                smoothed = min(newSeconds, oldSeconds + 30)
            }

            let changedEnough = abs(smoothed - oldSeconds) >= 5
            if changedEnough {
                lastTaxiEtaChangeAt = now
            } else if let lastTaxiEtaChangeAt,
                      now.timeIntervalSince(lastTaxiEtaChangeAt) > 90,
                      trackerAge < 60 {
                print("[TaxiETA BUG] eta stuck near \(Int(round(oldSeconds / 60)))m for 90s. Recalculating from current location.")
                smoothed = max(smoothed - 30, 0)
                self.lastTaxiEtaChangeAt = now
            }

            lastTaxiEtaSeconds = smoothed
            return smoothed
        }

        /// Keep showing the runway after touchdown, and don't let a wind guess
        /// replace one we saw the aircraft line up for.
        func rememberRunway(trackKey: String, name: String?, confirmed: Bool) {
            resetIfNeeded(trackKey: trackKey)
            guard let name else { return }
            if let existing = rememberedRunway, existing.confirmed, !confirmed { return }
            rememberedRunway = (name, confirmed)
        }

        func shouldLog(signature: String, now: Date) -> Bool {
            if signature != lastLogSignature {
                lastLogSignature = signature
                lastLogAt = now
                return true
            }

            if let lastLogAt, now.timeIntervalSince(lastLogAt) < 15 {
                return false
            }

            lastLogAt = now
            return true
        }

        func shouldLogTaxi(signature: String, now: Date) -> Bool {
            if signature != lastTaxiLogSignature {
                lastTaxiLogSignature = signature
                lastTaxiLogAt = now
                return true
            }

            if let lastTaxiLogAt, now.timeIntervalSince(lastTaxiLogAt) < 15 {
                return false
            }

            lastTaxiLogAt = now
            return true
        }

        private func resetIfNeeded(trackKey: String) {
            guard activeTrackKey != trackKey else { return }
            activeTrackKey = trackKey
            lastProgress = nil
            lastEtaMinutes = nil
            lastTaxiEtaSeconds = nil
            lastTaxiEtaChangeAt = nil
            rememberedRunway = nil
            lastLogSignature = nil
            lastLogAt = nil
            lastTaxiLogSignature = nil
            lastTaxiLogAt = nil
        }
    }

    private struct AircraftMatchCandidate {
        let aircraft: Aircraft
        let score: Int
        let hasCallsignMatch: Bool
        let hasRegistrationMatch: Bool

        var isUsable: Bool {
            hasCallsignMatch || hasRegistrationMatch
        }
    }

    // ------------------------------------------------------------
    // MARK: Inputs
    // ------------------------------------------------------------
    let flight: Flight
    @ObservedObject var fetcher: FlightFetcher

    let isExpanded: Bool
    let onToggleExpanded: () -> Void

    // ------------------------------------------------------------
    // MARK: ViewModel (Option B)
    // ------------------------------------------------------------
    @StateObject private var vm: FlightRowViewModel

    // ------------------------------------------------------------
    // MARK: Data / UI State
    // ------------------------------------------------------------
    // One shared radar feed for all cards (see AircraftDataFetcher.shared).
    @ObservedObject private var aircraftData = AircraftDataFetcher.shared
    // Flights tracked on this account's other devices (Firestore sync).
    @ObservedObject private var trackedStore = TrackedFlightsStore.shared
    @StateObject private var liveArrivalSmoothing = LiveArrivalSmoothingState()

    @State private var liveAircraftType: String?
    @State private var tailNumber: String?

    @State private var isTracking = false
    @State private var showLiveActivitiesDisabledAlert = false
    @State private var showAircraftInfo = false
    // Grows the airline/flight-number chip row with the user's text size (was a fixed 26pt).
    @ScaledMetric(relativeTo: .headline) private var chipRowHeight: CGFloat = 26
    @State private var fullMapAircraft: Aircraft?
    @State private var shareInfo: FlightShareInfo?
    @State private var logbookDraft: LogbookEntry?

    @State private var matchedAircraft: Aircraft?
    @State private var flightStatsEstimate: FlightStatsArrivalEstimate?
    /// Origin gate and departure times from FlightStats (inbound flights).
    @State private var departureInfo: FlightStatsDepartureInfo?
    @ObservedObject private var originService = OriginDepartureService.shared
    @ObservedObject private var weather = WeatherService.shared
    @ObservedObject private var airportDelays = AirportDelayService.shared
    @State private var pinnedICAO24: String?
    /// The plane found by tail/hex/callsign anywhere in the world, for inbound
    /// flights still outside the radar circle around BGR.
    @State private var worldAircraft: Aircraft?

    // ------------------------------------------------------------
    // MARK: Init (needed for StateObject vm)
    // ------------------------------------------------------------
    init(
        flight: Flight,
        fetcher: FlightFetcher,
        isExpanded: Bool,
        onToggleExpanded: @escaping () -> Void
    ) {
        self.flight = flight
        self.fetcher = fetcher
        self.isExpanded = isExpanded
        self.onToggleExpanded = onToggleExpanded
        _vm = StateObject(wrappedValue: FlightRowViewModel(flight: flight))
    }

    var body: some View {

        let now = Date()
        let liveArrival = liveArrivalMetrics(now: now)
        let state = liveArrival?.state ?? vm.state(now: now)
        let liveProgress = liveArrival?.progress ?? vm.liveProgress(now: now)
        let baseStatusColor = liveArrival.map { self.statusColor(for: $0) } ?? vm.statusColor()
        let ramp = flight.isArrival ? rampSnapshot(now: now, liveArrival: liveArrival) : nil
        let rightPillText = ramp?.headline ?? resolvedRightPillText(now: now, liveArrival: liveArrival)
        let statusColor = ramp.map { rampColor(for: $0.stage) }
            ?? (rightPillText == "LANDED" ? AppTheme.positive : baseStatusColor)
        let rampOnGround: Bool = {
            guard let stage = ramp?.stage else { return false }
            return !stage.isAirborne && stage != .cancelled
        }()
        let landedWhileTracking: Bool = isTracking && (state == .arrived || rampOnGround)

        VStack(spacing: 0) {

            // ───────────── MAIN CARD CONTENT ─────────────
            HStack(alignment: .top, spacing: 12) {

                // LEFT
                VStack(alignment: .leading, spacing: 6) {

                    GeometryReader { geo in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {

                                // Airline code in the airline's own color.
                                AirlineBadge(flight.airline, text: vm.shortAirline)

                                Text(flight.flightNumber)
                                    .fixedSize()
                                    .font(AppTheme.Typography.flightNumber)
                                    .foregroundStyle(AppTheme.primaryText)

                                if let type = displayAircraftType {
                                    InfoChip(text: type, systemImage: "airplane", color: AppTheme.primaryText)
                                        .onTapGesture { showAircraftInfo = true }
                                }

                                HStack(spacing: 6) {
                                    Group {
                                        if let tail = displayTailNumber, !tail.isEmpty {
                                            InfoChip(text: tail, color: AppTheme.primaryText)
                                                .onTapGesture { showAircraftInfo = true }
                                        } else {
                                            InfoChip(text: "—", color: AppTheme.tertiaryText)
                                        }
                                    }

                                    Button {
                                        let txt = flight.isArrival
                                            ? (ramp?.headline ?? liveArrival?.statusText ?? vm.stateTextForArrival(state: state, now: now))
                                            : vm.stateTextForDeparture(state: state, now: now)

                                        startOrToggleTracking(
                                            liveProgress: liveProgress,
                                            stateText: txt,
                                            liveArrival: liveArrival,
                                            ramp: ramp
                                        )
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: isTracking
                                                  ? "dot.radiowaves.left.and.right"
                                                  : (trackedElsewhere ? "icloud.fill" : "location.fill"))
                                                .font(.caption2)
                                                .symbolEffect(.variableColor.iterative, isActive: isTracking)

                                            Text(isTracking ? "Tracking" : (trackedElsewhere ? "On other device" : "Track"))
                                                .font(.caption2.bold())
                                                .contentTransition(.interpolate)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(
                                            Capsule().fill(isTracking ? AppTheme.positive.opacity(0.18) : AppTheme.accent.opacity(0.14))
                                        )
                                        .foregroundStyle(isTracking ? AppTheme.positive : AppTheme.accent)
                                        .animation(AppTheme.Motion.spring, value: isTracking)
                                    }
                                    // Inside a List row a default-style Button claims taps on the
                                    // whole row, so tapping anywhere on the card toggled tracking.
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(isTracking ? "Stop tracking flight" : "Track flight")

                                    // Star: keep this flight number in Favorites, every day.
                                    FavoriteStarButton(flight: flight)
                                }
                            }
                            .padding(.vertical, 1)
                        }
                        .frame(width: geo.size.width, alignment: .leading)
                    }
                    .frame(height: chipRowHeight)

                    Text(flight.city)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)

                    HStack(spacing: 12) {
                        if flight.isArrival {
                            let gateRaw = fetcher.gateForArrival(flight) ?? ""
                            let gate = gateRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                            let gateKnown = !(gate.isEmpty || gate == "-")

                            // A landed flight with no known gate showed "Gate –";
                            // leave the slot empty instead.
                            Text(gateKnown ? "Gate \(gate)" : (state == .arrived ? "" : "Gate –"))
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                                .frame(minWidth: 60, alignment: .leading)

                            FlightProgressBar(
                                progress: liveProgress,
                                label: progressLabel(for: state, progress: liveProgress)
                            )
                        } else {
                            let gateRaw = flight.bagOrGate
                            let gate = gateRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                            let display = (gate.isEmpty || gate == "-") ? "–" : gate

                            Text("Gate \(display)")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                                .frame(minWidth: 60, alignment: .leading)
                        }
                    }
                }

                Spacer()

                // RIGHT
                VStack(alignment: .trailing, spacing: 6) {
                    Text(flight.time)
                        .font(AppTheme.Typography.time)
                        .foregroundStyle(AppTheme.primaryText)

                    Text(localizing: rightPillText)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(statusColor.opacity(0.15))
                        .foregroundColor(statusColor)
                        .clipShape(Capsule())
                        .contentTransition(.interpolate)
                        .animation(AppTheme.Motion.spring, value: rightPillText)

                    if ramp == nil, let secondary = liveArrival?.secondaryStatusText {
                        Text(secondary)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
            }
            .padding()

            // ───────────── RAMP ARRIVAL STRIP ─────────────
            if let ramp, ramp.stage != .cancelled {
                RampArrivalStrip(snapshot: ramp, now: now, color: statusColor)
                    .padding(.horizontal)
                    .padding(.top, -8)
                    .padding(.bottom, isExpanded ? 4 : 14)
            }

            // ───────────── FAA DELAY ─────────────
            if let delay = faaDelay(state: state, ramp: ramp) {
                Label("\(delay.airport) \(delay.kind.rawValue.lowercased()): \(delay.detail)",
                      systemImage: delay.isSevere ? "exclamationmark.octagon.fill" : "clock.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(delay.isSevere ? AppTheme.danger : AppTheme.warning)
                    .lineLimit(isExpanded ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, isExpanded ? 4 : 14)
            }

            // ───────────── WENT AROUND ─────────────
            if flight.isArrival, RadarArrivalLog.shared[vm.trackID].isGoingAround(now: now) {
                Label("Broke off its landing, coming around again", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(AppTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, isExpanded ? 4 : 14)
            }

            // ───────────── PLANE STILL ON ITS EARLIER TRIP ─────────────
            if flight.isArrival, ramp?.stage == .scheduled,
               let landsAtOrigin = RadarArrivalLog.shared[vm.trackID].landsAtOrigin(now: now) {
                Label("Plane still flying to \(vm.originCode()), lands there about \(RampArrivalPlanner.airportTime(landsAtOrigin))",
                      systemImage: "airplane.circle")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, isExpanded ? 4 : 14)
            }

            // ───────────── EXPANDED DETAILS ─────────────
            if isExpanded {

                if let aircraft = matchedAircraft {
                    ZStack(alignment: .bottomTrailing) {
                        MiniAircraftMapView(aircraft: aircraft)

                        Label("Expand", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(8)
                    }
                        .frame(height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal)
                        .padding(.top, 6)
                        // Was a hidden double-tap; a single tap with a visible hint is discoverable.
                        .onTapGesture {
                            fullMapAircraft = aircraft
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Aircraft position map")
                        .accessibilityHint("Opens the full map")
                        .accessibilityAddTraits(.isButton)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "airplane.slash")
                            .font(.caption)
                        Text("Aircraft position unavailable")
                            .font(.caption)
                    }
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }

                // ───────────── FROM THE ORIGIN ─────────────
                if flight.isArrival, let origin = originSnapshot(ramp: ramp, now: now) {
                    Divider()
                    OriginDepartureTimelineView(snapshot: origin, color: statusColor)
                        .padding(.horizontal)
                        .padding(.vertical, 10)
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    infoRow("Aircraft", displayAircraftType ?? "—")
                    infoRow("Tail", displayTailNumber ?? "—")
                    infoRow("Status", flight.remarks)

                    let gateDetail: String = {
                        if flight.isArrival {
                            let g = (fetcher.gateForArrival(flight) ?? "")
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            return (g.isEmpty || g == "-") ? "—" : g
                        } else {
                            let g = flight.bagOrGate.trimmingCharacters(in: .whitespacesAndNewlines)
                            return (g.isEmpty || g == "-") ? "—" : g
                        }
                    }()

                    infoRow("Gate", gateDetail)
                    if let ramp {
                        infoRow("Arrival", ramp.stage.title)
                        if let landing = ramp.landingTime {
                            infoRow(ramp.stage.isAirborne ? "Lands" : "Landed",
                                    RampArrivalPlanner.airportTime(landing))
                        }
                        if let gateTime = ramp.gateTime, ramp.stage != .atGate {
                            infoRow("At gate", "~" + RampArrivalPlanner.airportTime(gateTime))
                        }
                        if let from = ramp.approachFrom {
                            infoRow("Coming from", "the \(from)")
                        }
                        if let runway = ramp.runway {
                            infoRow("Runway", ramp.runwayConfirmed ? runway : "\(runway) (likely, from wind)")
                        }
                        infoRow("Times from", ramp.source.rawValue)
                    }
                    if let aircraft = matchedAircraft {
                        infoRow("Live data", liveDataDescription(for: aircraft))
                    }
                    if let usual = vm.usualPunctuality {
                        infoRow("Past year", usual)
                    }
                    infoRow("Operator", flight.airline)
                    infoRow("Route", flight.city)
                }
                .font(.footnote)
                .foregroundStyle(AppTheme.secondaryText)
                .padding(.horizontal)
                .padding(.bottom, 12)

                // ───────────── SHARE / LOGBOOK ─────────────
                shareAndLogbookButtons
            }
        }
        .frame(minHeight: 96)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                .fill(AppTheme.cardFill)
                .shadow(color: AppTheme.cardShadow, radius: 10, x: 0, y: 4)
        )
        .overlay(
            // Tracked flights get a colored outline so they stand out on the board.
            RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                .stroke(isTracking ? AppTheme.positive.opacity(0.7) : AppTheme.cardStroke,
                        lineWidth: isTracking ? 1.5 : 1)
        )
        .overlay(alignment: .leading) {
            // Airline color stripe down the left edge.
            Capsule()
                .fill(AirlineBrand.lookup(flight.airline).color.gradient)
                .frame(width: 4)
                .padding(.vertical, 14)
                .padding(.leading, 3)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        // A small success tap when a tracked flight touches down while you watch.
        .sensoryFeedback(trigger: landedWhileTracking) { old, new in
            !old && new ? .success : nil
        }

        // GRAB HANDLE
        .overlay(alignment: .bottom) {
            Capsule()
                .fill(AppTheme.tertiaryText.opacity(0.6))
                .frame(width: 90, height: 5)
                .padding(.bottom, 9)
                .onTapGesture {
                    Haptics.tap()
                    withAnimation(AppTheme.Motion.spring) {
                        onToggleExpanded()
                    }
                }
        }

        // ✅ Push Live Activity updates while tracking
        // Re-run on progress changes and on any change the ramp view shows
        // (stage, minutes, gate…); progress alone stops moving after touchdown,
        // which froze the Live Activity during taxi.
        // The board remarks and a once-a-minute tick are in the key too, so delay
        // and "departed" alerts fire even while progress isn't moving.
        .task(id: "\(Int(liveProgress * 1000))|\(ramp?.updateKey ?? "")|\(isTracking)|\(flight.remarks)|\(Int(now.timeIntervalSince1970 / 60))") {
            guard isTracking else { return }

            let now = Date()

            if flight.isArrival {
                let currentState = liveArrival?.state ?? vm.state(now: now)
                let txt = ramp?.headline ?? liveArrival?.statusText ?? vm.stateTextForArrival(state: currentState, now: now)
                let window = liveArrival?.window ?? {
                    let duration = vm.routeDuration()
                    return duration.flatMap { vm.flightTimeWindow(duration: $0) }
                }()

                let terminal = ramp.map { !$0.stage.isAirborne } ?? vm.isTerminalStatusForArrival(txt)
                let progressToSend = terminal ? 1.0 : liveProgress

                FlightLiveActivityManager.update(
                    status: txt,
                    progress: progressToSend,
                    eta: terminal ? nil : (ramp?.landingTime ?? window?.end),
                    startTime: terminal ? nil : window?.start,
                    endTime: terminal ? nil : window?.end,
                    ramp: ramp
                )
                trackedStore.updateLive(
                    id: vm.trackID,
                    status: txt,
                    progress: progressToSend,
                    eta: terminal ? nil : window?.end,
                    aircraft: matchedAircraft
                )
                sendFlightAlerts(ramp: ramp, now: now)
            } else {
                let currentState = vm.state(now: now)
                let txt = vm.stateTextForDeparture(state: currentState, now: now)

                let window = vm.departureTimeWindow()

                let terminal = vm.isTerminalStatusForDeparture(txt)
                let progressToSend = terminal ? 1.0 : liveProgress

                FlightLiveActivityManager.update(
                    status: txt,
                    progress: progressToSend,
                    eta: terminal ? nil : window?.end,
                    startTime: terminal ? nil : window?.start,
                    endTime: terminal ? nil : window?.end
                )
                trackedStore.updateLive(
                    id: vm.trackID,
                    status: txt,
                    progress: progressToSend,
                    eta: terminal ? nil : window?.end,
                    aircraft: matchedAircraft
                )
                sendFlightAlerts(ramp: nil, now: now)
            }
        }

        // Hand live-radar / FlightStats times to the "Next arrival" home screen widget.
        .task(id: ramp?.updateKey ?? "") {
            guard let ramp else { return }
            NextArrivalsWidgetFeed.shared.cardUpdated(
                flight: flight,
                trackID: vm.trackID,
                origin: vm.originCode() == "—" ? flight.city : vm.originCode(),
                snapshot: ramp
            )
        }

        .onReceive(NotificationCenter.default.publisher(for: .liveActivityStateChanged)) { _ in
            isTracking = FlightLiveActivityManager.isTracking(id: vm.trackID)
        }

        .onChange(of: flight.id) {
            vm.update(flight: flight)
            isTracking = FlightLiveActivityManager.isTracking(id: vm.trackID)
            resolveAircraftMatch()
        }

        .onAppear {
            isTracking = FlightLiveActivityManager.isTracking(id: vm.trackID)

            aircraftData.beginUpdates()
            resolveAircraftMatch()
            if flight.isArrival {
                // Wind tells us which runway is in use.
                Task { await weather.refresh() }
            }
        }

        // The plane, gates, times and cancellations from the flight's own page,
        // looked up again while the card stays on screen.
        .task(id: vm.trackID) {
            while !Task.isCancelled {
                let details = await BangorFlightLookup.details(
                    airline: vm.flightStatsAirlineCode,
                    number: flight.flightNumber,
                    date: flight.date,
                    isArrival: flight.isArrival
                )
                if Task.isCancelled { return }
                if let details {
                    if let type = AircraftFetcher.normalize(details.equipment) { liveAircraftType = type }
                    if let tail = details.tailNumber { tailNumber = tail }
                    if flight.isArrival {
                        fetcher.cacheArrivalGateFromFlightStats(for: flight, gate: details.arrivalGate)
                    }
                    flightStatsEstimate = details.arrival
                    departureInfo = details.departure
                    // The view model reads the cancellation itself.
                    vm.objectWillChange.send()
                }
                let wait = details == nil ? BangorFlightLookup.retryAfter : BangorFlightLookup.lifetime
                try? await Task.sleep(nanoseconds: UInt64(wait + 5) * 1_000_000_000)
            }
        }

        // While an inbound card is open, follow the plane from its origin
        // gate (taxi out, takeoff) once a minute.
        .task(id: "\(isExpanded)|\(displayTailNumber ?? "")|\(departureInfo?.airportCode ?? "")") {
            guard isExpanded, flight.isArrival, vm.isWithinLiveTrackingWindow(now: Date()) else { return }
            while !Task.isCancelled {
                await originService.refresh(
                    key: vm.trackID,
                    icao24Hint: matchedAircraft?.icao24,
                    registration: displayTailNumber,
                    origin: originAirport?.coordinate,
                    scheduledDeparture: departureInfo?.scheduledDeparture
                )
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
            }
        }

        // Live position anywhere en route: when the card is open or tracked and
        // the BGR radar feed doesn't have the plane yet, look it up worldwide by
        // tail or callsign: every 20 seconds, then less often while nothing turns
        // up (it may not have left yet), up to every 5 minutes.
        .task(id: "\(isExpanded)|\(isTracking)|\(displayTailNumber ?? "")|\(flight.flightNumber)") {
            guard isExpanded || isTracking else { return }
            var pause: UInt64 = 20
            while !Task.isCancelled {
                if vm.isWithinLiveTrackingWindow(now: Date()) {
                    let inFeed = matchedAircraft.map { matched in
                        aircraftData.aircrafts.contains { $0.icao24 == matched.icao24 }
                    } ?? false
                    if !inFeed {
                        let found = await AircraftWorldLookup.find(
                            registration: displayTailNumber,
                            hex: pinnedICAO24,
                            callsigns: expectedCallsigns,
                            origin: flight.isArrival ? originAirport?.coordinate : nil
                        )
                        if Task.isCancelled { return }
                        pause = found == nil ? min(pause * 2, 300) : 20
                        worldAircraft = found
                        resolveAircraftMatch()
                    }
                }
                try? await Task.sleep(nanoseconds: pause * 1_000_000_000)
            }
        }

        .onDisappear {
            aircraftData.endUpdates()
        }

        .onChange(of: isExpanded) {
            if isExpanded {
                resolveAircraftMatch()
            }
        }
        // `aircrafts` compares by aircraft id only, so onChange(of:) never fired when
        // a plane moved and the card kept showing its first position. React to
        // every publish instead, using the new value (onReceive fires before the
        // property is updated).
        .onReceive(aircraftData.$aircrafts) { latest in
            resolveAircraftMatch(using: latest)
        }
        .onChange(of: tailNumber) {
            resolveAircraftMatch()
        }
        .onChange(of: liveAircraftType) {
            resolveAircraftMatch()
        }

        .sheet(isPresented: $showAircraftInfo) {
            if let info = resolveAircraftInfo(type: displayAircraftType) {
                AircraftInfoSheet(info: info)
            } else {
                VStack(spacing: 10) {
                    Text("No additional aircraft information available.")
                        .font(.headline)
                    Text("Type: \(displayAircraftType ?? "—")")
                        .foregroundStyle(.secondary)
                }
                .padding()
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $fullMapAircraft) { aircraft in
            FullAircraftMapView(aircraft: aircraft)
        }
        .sheet(item: $shareInfo) { info in
            FlightShareSheet(info: info)
        }
        .sheet(item: $logbookDraft) { draft in
            LogbookEditView(entry: draft, isNew: !LogbookStore.shared.contains(id: draft.id))
        }
        .alert("Tracking with notifications", isPresented: $showLiveActivitiesDisabledAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("You'll still get a notification when this flight takes off, lands or is delayed. Turn on Live Activities for Airwaytracker in Settings to also see it on your Lock Screen.")
        }
    }

    // ------------------------------------------------------------
    // MARK: Share + Logbook
    // ------------------------------------------------------------
    private var shareAndLogbookButtons: some View {
        HStack(spacing: 10) {
            cardActionButton("Share", systemImage: "square.and.arrow.up") {
                shareInfo = makeShareInfo()
            }
            cardActionButton("Add to Logbook", systemImage: "book.pages") {
                logbookDraft = makeLogbookDraft()
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 22)
    }

    /// Borderless on purpose: inside a List row any other button style makes
    /// a tap anywhere on the card press every button in it.
    private func cardActionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(AppTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip + 2, style: .continuous))
                .foregroundStyle(AppTheme.accent)
        }
        .buttonStyle(.borderless)
    }

    /// The flight as it looks right now, for the share card and message.
    private func makeShareInfo() -> FlightShareInfo {
        let now = Date()
        let live = liveArrivalMetrics(now: now)
        let state = live?.state ?? vm.state(now: now)
        let ramp = flight.isArrival ? rampSnapshot(now: now, liveArrival: live) : nil
        let status = flight.isArrival
            ? (ramp?.headline ?? live?.statusText ?? vm.stateTextForArrival(state: state, now: now))
            : vm.stateTextForDeparture(state: state, now: now)
        let origin = vm.originCode()
        let eta: Date? = flight.isArrival
            ? (ramp?.landingTime ?? live?.window?.end)
            : vm.departureTimeWindow()?.start

        return FlightShareInfo(
            airlineCode: vm.shortAirline,
            flightNumber: flight.flightNumber,
            city: flight.city,
            originCode: flight.isArrival ? origin : "BGR",
            destinationCode: flight.isArrival ? "BGR" : origin,
            isArrival: flight.isArrival,
            scheduledTime: flight.time,
            status: status,
            progress: live?.progress ?? vm.liveProgress(now: now),
            eta: vm.isCancelled ? nil : eta,
            gate: gateDetailForThisFlight(),
            aircraftType: displayAircraftType,
            tailNumber: displayTailNumber,
            date: flight.date
        )
    }

    /// A logbook entry filled in from this card. Uses the flight's own id, so
    /// adding the same flight twice edits the first entry instead.
    private func makeLogbookDraft() -> LogbookEntry {
        if let existing = LogbookStore.shared.entries.first(where: { $0.id == vm.trackID }) {
            return existing
        }
        let origin = vm.originCode()
        let other = origin == "—" ? "" : origin
        return LogbookEntry(
            id: vm.trackID,
            date: flight.date,
            role: .worked,
            airlineCode: AirlineCodes.marketing(for: vm.shortAirline),
            flightNumber: flight.flightNumber,
            originCode: flight.isArrival ? other : "BGR",
            destinationCode: flight.isArrival ? "BGR" : other,
            aircraftType: displayAircraftType ?? "",
            tailNumber: displayTailNumber ?? "",
            gate: gateDetailForThisFlight() ?? "",
            notes: "",
            durationMinutes: vm.routeDuration().map { Int($0 / 60) },
            createdAt: Date()
        )
    }

    // ------------------------------------------------------------
    // MARK: Small UI Helpers
    // ------------------------------------------------------------
    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(localizing: title)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
    }

    /// The FAA delay holding this flight up, while it's still on the ground.
    private func faaDelay(state: ArrivalFlightState, ramp: RampArrivalSnapshot?) -> FAAAirportEvent? {
        let other = vm.originCode()
        guard !vm.isCancelled, other != "—" else { return nil }
        if flight.isArrival {
            guard state == .notDeparted, ramp?.stage == .scheduled else { return nil }
        } else {
            let hasLeft = ["DEPART", "AIRBORNE", "WHEELS UP"].contains { flight.remarks.uppercased().contains($0) }
            guard !hasLeft else { return nil }
        }
        // Today's delays say nothing about tomorrow's flights.
        let due = flight.isArrival ? vm.arrivalTargetDate() : vm.expectedDepartureDate()
        guard let due, abs(due.timeIntervalSinceNow) < 6 * 60 * 60 else { return nil }
        return FAAAirportEvent.affecting(
            from: flight.isArrival ? other : "BGR",
            to: flight.isArrival ? "BGR" : other,
            in: airportDelays.events
        ).first
    }

    /// Which radar feeds back up the position shown, e.g.
    /// "adsb.fi + adsb.lol ✓" when two feeds agree.
    private func liveDataDescription(for aircraft: Aircraft) -> String {
        let sources = aircraft.confirmingSources.isEmpty ? [aircraft.source] : aircraft.confirmingSources
        let joined = sources.joined(separator: " + ")
        let age = Int(max(0, Date().timeIntervalSince(aircraft.positionTimestamp ?? aircraft.lastSeen)))
        let ageText = age < 60 ? "\(age)s ago" : "\(age / 60)m ago"
        return aircraft.isCrossChecked ? "\(joined) ✓ · \(ageText)" : "\(joined) · \(ageText)"
    }

    private func resolvedRightPillText(
        now: Date,
        liveArrival: LiveArrivalMetrics?
    ) -> String {
        if flight.isArrival, let liveArrival {
            return liveArrival.statusText
        }

        return vm.rightPillText(now: now, isTracking: isTracking)
    }

    private func statusColor(for liveArrival: LiveArrivalMetrics) -> Color {
        switch liveArrival.phase {
        case .stale:
            return AppTheme.warning
        case .landed:
            return AppTheme.positive
        case .landing, .finalApproach, .approach, .enroute:
            return AppTheme.accent
        }
    }

    private func progressLabel(for state: ArrivalFlightState, progress: Double) -> String? {
        switch state {
        case .notDeparted: return nil
        case .inFlight:    return "\(Int(progress * 100))%"
        // The status pill already says LANDED / CANCELLED.
        case .arrived:     return nil
        case .cancelled:   return nil
        }
    }

    // ------------------------------------------------------------
    // MARK: Aircraft Type (kept here since it depends on live fetch + fallback table)
    // ------------------------------------------------------------
    public let FlightNumberToAircraftType: [String: String] = [
        "AA5891": "E145",
        "AA5892": "E145",
        "AA5898": "E145",
        "AA5910": "E145",
        "AA5669": "CRJ700",
        "AA5023": "CRJ700",
        "AA5024": "CRJ700",
        "AA5183": "CRJ700",
        "AA5330": "E175",
        "AA5416": "E175",
        "PDT5891": "E145",
        "ENY5669": "CRJ700"
    ]

    private var fallbackAircraftType: String? {
        let key = "\(vm.shortAirline)\(flight.flightNumber)"

        // The tail number says exactly which plane it is.
        if let record = AircraftDatabase.shared.record(registration: tailNumber),
           let code = AircraftFetcher.normalize(record.typeCode) {
            return code
        }

        if let live = liveAircraftType,
           let code = AircraftFetcher.normalize(live) {
            return code
        }

        if !flight.aircraftType.isEmpty,
           let code = AircraftFetcher.normalize(flight.aircraftType) {
            return code
        }

        if let fallback = FlightNumberToAircraftType[key] {
            return fallback
        }

        return nil
    }

    private var displayAircraftType: String? {
        if let tracked = matchedAircraft?.typeCode,
           let code = AircraftFetcher.normalize(tracked) {
            return code
        }

        return fallbackAircraftType
    }

    /// The origin airport from FlightStats, or from the board's city text.
    private var originAirport: RouteNetworkAirport? {
        BGRRouteNetwork.airport(code: departureInfo?.airportCode)
            ?? BGRRouteNetwork.airport(matchingBoardCity: flight.city, airline: flight.airline)
    }

    private func originSnapshot(ramp: RampArrivalSnapshot?, now: Date) -> OriginDepartureSnapshot? {
        let gate = (fetcher.gateForArrival(flight) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return OriginDepartureSnapshot.build(
            departure: departureInfo,
            trace: originService.milestones[vm.trackID],
            boardOrigin: originAirport,
            ramp: ramp,
            bgrGate: gate.isEmpty || gate == "-" ? nil : gate,
            now: now
        )
    }

    private var displayTailNumber: String? {
        if let tailNumber, !tailNumber.isEmpty {
            return tailNumber
        }

        return matchedAircraft?.registration
    }

    // ------------------------------------------------------------
    // MARK: Aircraft Matching (unchanged)
    // ------------------------------------------------------------
    private var expectedCallsigns: [String] {
        RadioCallsigns.candidates(boardCode: vm.shortAirline, flightNumber: flight.flightNumber)
    }

    private func resolveAircraftMatch(using latest: [Aircraft]? = nil) {
        // Don't attach a live aircraft to a row for another day's flight.
        guard vm.isWithinLiveTrackingWindow(now: Date()) else {
            if matchedAircraft != nil {
                matchedAircraft = nil
                pinnedICAO24 = nil
            }
            return
        }

        let expectedCallsigns = self.expectedCallsigns
        let normalizedTail = normalizedRegistration(displayTailNumber)
        let expectedType = fallbackAircraftType

        let nearby = latest ?? aircraftData.aircrafts
        // A plane still far from BGR (e.g. leaving DCA) isn't in the shared
        // radar feed, so also consider the one found by the worldwide lookup.
        var pool = nearby
        if let worldAircraft, !nearby.contains(where: { $0.icao24 == worldAircraft.icao24 }) {
            pool.append(worldAircraft)
        }

        let candidates = pool
            .map {
                matchCandidate(
                    for: $0,
                    expectedCallsigns: expectedCallsigns,
                    normalizedTail: normalizedTail,
                    expectedType: expectedType
                )
            }
            .filter(\.isUsable)

        let selected: AircraftMatchCandidate? = {
            guard let best = candidates.max(by: { lhs, rhs in lhs.score < rhs.score }) else {
                return nil
            }

            guard let pinned = pinnedICAO24,
                  let pinnedCandidate = candidates.first(where: { $0.aircraft.icao24 == pinned }) else {
                return best
            }

            // Keep the current live track if it is still strongly competitive, which helps
            // avoid hopping between the same flight on refresh.
            return pinnedCandidate.score + 15 >= best.score ? pinnedCandidate : best
        }()

        if let selected {
            let aircraft = selected.aircraft
            if tailNumber == nil || tailNumber?.isEmpty == true,
               let registration = aircraft.registration,
               !registration.isEmpty {
                tailNumber = registration
            }

            pinnedICAO24 = aircraft.icao24
            matchedAircraft = aircraft
        } else {
            pinnedICAO24 = nil
            matchedAircraft = nil
        }
    }

    // ------------------------------------------------------------
    // MARK: Live Activity Start/Stop (uses vm for ids/time windows)
    // ------------------------------------------------------------
    private func startOrToggleTracking(
        liveProgress: Double,
        stateText: String,
        liveArrival: LiveArrivalMetrics?,
        ramp: RampArrivalSnapshot?
    ) {
        if FlightLiveActivityManager.isTracking(id: vm.trackID) {
            Haptics.tap()
            FlightLiveActivityManager.stop()
            trackedStore.untrack(id: vm.trackID)
            isTracking = false
            return
        }

        let origin = vm.originCode()
        let destination = "BGR"
        let phase: FlightPhase = flight.isArrival ? .arrival : .departure

        let window: (start: Date, end: Date)? = {
            if flight.isArrival {
                if let liveArrival {
                    return liveArrival.window
                }
                let duration = vm.routeDuration()
                return duration.flatMap { vm.flightTimeWindow(duration: $0) }
            } else {
                return vm.departureTimeWindow()
            }
        }()

        let terminal = ramp.map { !$0.stage.isAirborne } ?? vm.isTerminalStatus(stateText)
        let progressToSend: Double = terminal ? 1.0 : liveProgress

        let started = FlightLiveActivityManager.start(
            id: vm.trackID,
            flightNumber: "\(vm.shortAirline)\(flight.flightNumber)",
            origin: origin,
            destination: destination,
            originFullName: flight.city,
            phase: phase,
            gate: gateDetailForThisFlight(),
            aircraftType: displayAircraftType,
            tailNumber: displayTailNumber,
            status: stateText,
            progress: progressToSend,
            eta: terminal ? nil : (ramp?.landingTime ?? window?.end),
            startTime: terminal ? nil : window?.start,
            endTime: terminal ? nil : window?.end,
            ramp: ramp
        )

        Haptics.success()
        isTracking = started
        if !started {
            // Live Activities are off: still track, with plain notifications
            // for takeoff, landing and delays.
            FlightLiveActivityManager.startAlertsOnly(id: vm.trackID)
            isTracking = true
            showLiveActivitiesDisabledAlert = true
        }

        // Sync to the account so other devices and followers see it.
        let position = matchedAircraft.map { $0.realCoordinate ?? $0.coordinate }
        trackedStore.track(TrackedFlightRecord(
            id: vm.trackID,
            ownerUid: "",
            ownerName: "",
            airlineCode: vm.shortAirline,
            flightNumber: flight.flightNumber,
            city: flight.city,
            originCode: flight.isArrival ? origin : "BGR",
            destinationCode: flight.isArrival ? "BGR" : origin,
            isArrival: flight.isArrival,
            scheduledTime: flight.time,
            flightDate: flight.date,
            status: stateText,
            progress: progressToSend,
            eta: terminal ? nil : window?.end,
            gate: gateDetailForThisFlight(),
            aircraftType: displayAircraftType,
            tailNumber: displayTailNumber,
            latitude: position?.latitude,
            longitude: position?.longitude,
            altitudeFeet: matchedAircraft?.altitude.map { $0 * 3.28084 },
            speedKnots: matchedAircraft?.speedKnots,
            liveSources: matchedAircraft?.confirmingSources ?? [],
            deviceName: UIDevice.current.name
        ))
    }

    // ------------------------------------------------------------
    // MARK: Flight alerts (takeoff / landing / delay notifications)
    // ------------------------------------------------------------
    /// Sends a notification the first time the tracked flight takes off, lands,
    /// gets delayed or is cancelled. Only counts things we actually know (radar,
    /// the board, FlightStats), not schedule guesses.
    private func sendFlightAlerts(ramp: RampArrivalSnapshot?, now: Date) {
        let remarks = flight.remarks.uppercased()
        let scheduled = vm.dateWithTime(flight.time, on: flight.date)

        let input: FlightAlertInput
        if flight.isArrival {
            let stage = ramp?.stage
            let onGround = stage == .landed || stage == .taxiing || stage == .atGate
            let landedConfirmed = onGround && (
                ramp?.source == .live
                || remarks.contains("LANDED")
                || remarks.contains("ARRIVED")
                || flightStatsEstimate?.isActual == true
            )
            let airborneConfirmed = ramp?.source == .live && (stage?.isAirborne ?? false) && stage != .scheduled
            input = FlightAlertInput(
                id: vm.trackID,
                flightLabel: "\(vm.shortAirline) \(flight.flightNumber)",
                city: flight.city,
                isArrival: true,
                isAirborne: airborneConfirmed,
                hasLanded: landedConfirmed,
                hasDeparted: false,
                isCancelled: vm.isCancelled,
                scheduledTime: scheduled,
                expectedTime: vm.arrivalTargetDate()
            )
        } else {
            let expected = vm.expectedDepartureDate()
            let boardSaysGone = ["DEPART", "AIRBORNE", "WHEELS UP"].contains { remarks.contains($0) }
            let radarSaysGone = matchedAircraft?.isOnGround != true && (matchedAircraft?.altitude ?? 0) > 150
            // Late but still on the ground here, so it hasn't left.
            let radarSaysHere = matchedAircraft?.isOnGround == true
            let wellPastTime = !radarSaysHere && expected.map { now.timeIntervalSince($0) > 15 * 60 } ?? false
            input = FlightAlertInput(
                id: vm.trackID,
                flightLabel: "\(vm.shortAirline) \(flight.flightNumber)",
                city: flight.city,
                isArrival: false,
                isAirborne: false,
                hasLanded: false,
                hasDeparted: boardSaysGone || radarSaysGone || wellPastTime,
                isCancelled: vm.isCancelled,
                scheduledTime: scheduled,
                expectedTime: expected
            )
        }

        FlightAlertNotifier.evaluate(
            input,
            liveActivityRunning: FlightLiveActivityManager.hasLiveActivity(id: vm.trackID)
        )
    }

    /// Tracked from another device signed in to the same account.
    private var trackedElsewhere: Bool {
        !isTracking && trackedStore.isTrackedOnAnyDevice(id: vm.trackID)
    }

    private func gateDetailForThisFlight() -> String? {
        let raw: String = {
            if flight.isArrival {
                return fetcher.gateForArrival(flight) ?? ""
            } else {
                return flight.bagOrGate
            }
        }()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "-" { return nil }
        return trimmed
    }

    private func matchCandidate(
        for aircraft: Aircraft,
        expectedCallsigns: [String],
        normalizedTail: String?,
        expectedType: String?
    ) -> AircraftMatchCandidate {
        var score = 0
        var hasCallsignMatch = false
        var hasRegistrationMatch = false

        // ADS-B callsigns are space-padded ("AAL5891 "). Compare the trimmed value
        // exactly: a prefix match let AA58 latch onto AAL5891.
        let callsign = (aircraft.callsign ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if !callsign.isEmpty, expectedCallsigns.contains(callsign) {
            hasCallsignMatch = true
            score += 120
        }

        if let aircraftRegistration = normalizedRegistration(aircraft.registration),
           let normalizedTail,
           aircraftRegistration == normalizedTail {
            hasRegistrationMatch = true
            score += 160
        }

        if let expectedType,
           let actualType = AircraftFetcher.normalize(aircraft.typeCode),
           actualType == expectedType {
            score += hasCallsignMatch || hasRegistrationMatch ? 20 : 0
        }

        if (hasCallsignMatch || hasRegistrationMatch),
           let altitude = aircraft.altitude, altitude > feet(500) {
            score += 5
        }

        return AircraftMatchCandidate(
            aircraft: aircraft,
            score: score,
            hasCallsignMatch: hasCallsignMatch,
            hasRegistrationMatch: hasRegistrationMatch
        )
    }

    private func normalizedRegistration(_ raw: String?) -> String? {
        raw?
            .uppercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func liveArrivalMetrics(now: Date) -> LiveArrivalMetrics? {
        guard flight.isArrival, let aircraft = matchedAircraft else { return nil }
        if vm.isCancelled { return nil }
        guard let origin = vm.originCoordinate() else { return nil }

        let destination = CLLocationCoordinate2D.bgr
        let trackerCoordinate = aircraft.realCoordinate ?? aircraft.coordinate
        if isFlyingAnotherFlight(aircraft, at: trackerCoordinate, origin: origin) {
            noteEarlierTrip(aircraft, at: trackerCoordinate, origin: origin, now: now)
            return nil
        }
        let routeDistance = max(distance(from: origin, to: destination), 1)
        let remainingDistance = distance(from: trackerCoordinate, to: destination)
        let fromOriginDistance = distance(from: origin, to: trackerCoordinate)
        let remainingDistanceNM = remainingDistance / 1852
        let trackKey = "\(vm.trackID)_\(aircraft.icao24)"
        let trackerAge = trackerAge(for: aircraft, now: now)
        let approachingDestination = isApproachingDestination(
            aircraft: aircraft,
            from: trackerCoordinate,
            to: destination
        )

        let etaResult = calculateLiveEta(
            aircraft: aircraft,
            coordinate: trackerCoordinate,
            destination: destination,
            distanceToDestinationNM: remainingDistanceNM,
            trackerAge: trackerAge,
            approachingDestination: approachingDestination
        )

        if etaResult.phase == .stale {
            let fallbackState = vm.state(now: now)
            let fallbackProgress = vm.liveProgress(now: now)
            let fallbackTarget = vm.arrivalTargetDate()
            let fallbackWindow = inferredWindow(now: now, progress: fallbackProgress, target: fallbackTarget)
            let metrics = LiveArrivalMetrics(
                state: fallbackState,
                progress: fallbackProgress,
                statusText: vm.stateTextForArrival(state: fallbackState, now: now),
                secondaryStatusText: nil,
                window: fallbackWindow,
                phase: etaResult.phase,
                confidence: etaResult.confidence,
                reason: etaResult.reason,
                etaMinutes: nil,
                distanceToDestinationNM: remainingDistanceNM
            )
            logArrivalCard(metrics, aircraft: aircraft, oldProgress: nil, now: now)
            return metrics
        }

        let altitude = aircraft.altitude ?? 0
        let nearOrigin = fromOriginDistance <= nauticalMiles(8)
        let airborne = aircraft.isOnGround != true
            && (altitude >= feet(1500) || (!nearOrigin && fromOriginDistance >= nauticalMiles(20)))

        if !airborne && remainingDistanceNM > 30 {
            if nearOrigin, aircraft.isOnGround == true, trackerAge <= 90 {
                RadarArrivalLog.shared[vm.trackID].noteWaitingAtOrigin(
                    flightTime: usualFlightTime(distanceNM: remainingDistanceNM),
                    taxiOut: usualTaxiOut,
                    isTaxiing: (aircraft.speedKnots ?? 0) >= 3,
                    now: now
                )
            }
            let target = vm.arrivalTargetDate()
            let progress = min(max(1 - (remainingDistance / routeDistance), 0), 1)
            return LiveArrivalMetrics(
                state: .notDeparted,
                progress: 0,
                statusText: flight.remarks.isEmpty ? "Scheduled" : flight.remarks,
                secondaryStatusText: nil,
                window: inferredWindow(now: now, progress: progress, target: target),
                phase: .enroute,
                confidence: .low,
                reason: "Aircraft is still near origin",
                etaMinutes: nil,
                distanceToDestinationNM: remainingDistanceNM
            )
        }

        var memory = RadarArrivalLog.shared[vm.trackID]
        if etaResult.phase == .landed {
            // Parked here hours early means it's still between earlier trips.
            guard memory.noteLanded(
                speedKnots: aircraft.speedKnots,
                published: publishedLandingTime(),
                now: now
            ) else { return nil }
        } else if let minutes = etaResult.etaMinutes {
            memory.noteInFlight(
                landing: now.addingTimeInterval(TimeInterval(minutes * 60)),
                distanceNM: remainingDistanceNM,
                now: now
            )
            if let altitude = aircraft.altitude {
                memory.noteHeight(
                    feetAboveField: metersToFeet(altitude) - 192,
                    distanceNM: remainingDistanceNM,
                    now: now
                )
            }
        }
        RadarArrivalLog.shared[vm.trackID] = memory
        // It already landed here; this is the same plane leaving again.
        if etaResult.phase != .landed, memory.landedAt != nil { return nil }

        let rawProgress = 1 - (remainingDistance / routeDistance)
        let adjustedProgress = adjustedLiveProgress(
            rawProgress,
            phase: etaResult.phase,
            distanceToDestinationNM: remainingDistanceNM
        )
        let smoothedProgress = liveArrivalSmoothing.smoothProgress(
            trackKey: trackKey,
            newValue: adjustedProgress,
            phase: etaResult.phase,
            approachingDestination: approachingDestination
        )
        let displayedEta = liveArrivalSmoothing.smoothEta(
            trackKey: trackKey,
            newEta: etaResult.etaMinutes,
            phase: etaResult.phase,
            distanceToDestinationNM: remainingDistanceNM
        )

        let state: ArrivalFlightState = etaResult.phase == .landed ? .arrived : .inFlight
        let statusText = liveStatusText(
            phase: etaResult.phase,
            etaMinutes: displayedEta,
            trackKey: trackKey,
            now: now
        )
        let taxi: TaxiEtaResult? = etaResult.phase == .landed
            ? taxiEtaResult(aircraft: aircraft, trackKey: trackKey, now: now, trackerAge: trackerAge)
            : nil
        let secondaryStatusText = taxi?.statusText
        let target = displayedEta.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
        let window = etaResult.phase == .landing || etaResult.phase == .landed
            ? nil
            : inferredWindow(now: now, progress: smoothedProgress.value, target: target)

        let metrics = LiveArrivalMetrics(
            state: state,
            progress: smoothedProgress.value,
            statusText: statusText,
            secondaryStatusText: secondaryStatusText,
            window: window,
            phase: etaResult.phase,
            confidence: etaResult.confidence,
            reason: etaResult.reason,
            etaMinutes: displayedEta,
            distanceToDestinationNM: remainingDistanceNM,
            rampInput: RampLiveInput(
                phase: rampPhase(etaResult.phase),
                etaMinutes: displayedEta,
                coordinate: trackerCoordinate,
                trackDegrees: aircraft.movementBearingDegrees ?? aircraft.displayHeading,
                groundSpeedKnots: aircraft.speedKnots,
                landedAt: etaResult.phase == .landed ? memory.landedAt : nil,
                taxiSecondsRemaining: taxi?.secondsRemaining
            )
        )
        logArrivalCard(metrics, aircraft: aircraft, oldProgress: smoothedProgress.oldValue, now: now)
        return metrics
    }

    private func calculateLiveEta(
        aircraft: Aircraft,
        coordinate: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        distanceToDestinationNM: Double,
        trackerAge: TimeInterval,
        approachingDestination: Bool
    ) -> LiveEtaResult {
        if isLanded(
            aircraft: aircraft,
            coordinate: coordinate,
            destination: destination,
            distanceToDestinationNM: distanceToDestinationNM
        ) {
            return LiveEtaResult(
                etaMinutes: 0,
                confidence: .high,
                phase: .landed,
                reason: "Aircraft is inside airport area with low altitude or speed"
            )
        }

        if trackerAge > 90 {
            return LiveEtaResult(
                etaMinutes: nil,
                confidence: .stale,
                phase: .stale,
                reason: "Tracker data is older than 90 seconds"
            )
        }

        if isLandingNow(aircraft: aircraft, distanceToDestinationNM: distanceToDestinationNM) {
            return LiveEtaResult(
                etaMinutes: 0,
                confidence: .high,
                phase: .landing,
                reason: "Aircraft is over the runway environment"
            )
        }

        let approach = approachPath(for: aircraft, at: coordinate, distanceNM: distanceToDestinationNM)
        let seconds = LandingEstimate.seconds(
            distanceNM: approach.miles,
            speedKnots: aircraft.speedKnots,
            altitudeFeet: aircraft.altitude.map(metersToFeet),
            verticalRateFPM: aircraft.verticalRateFPM,
            finalKnots: approach.finalKnots
        )
        let rawEta = max(1, Int(ceil(seconds / 60)))
        let descending = (aircraft.verticalRateFPM ?? 0) < -100

        if distanceToDestinationNM <= 5 {
            return LiveEtaResult(
                etaMinutes: clamp(rawEta, min: 1, max: 9),
                confidence: .high,
                phase: .finalApproach,
                reason: "Aircraft is within 5 NM of destination"
            )
        }

        if distanceToDestinationNM <= 10 {
            return LiveEtaResult(
                etaMinutes: clamp(rawEta, min: 2, max: 14),
                confidence: .high,
                phase: .approach,
                reason: "Aircraft is within 10 NM of destination"
            )
        }

        if distanceToDestinationNM <= 30 && (approachingDestination || descending) {
            return LiveEtaResult(
                etaMinutes: clamp(rawEta, min: 3, max: 20),
                confidence: .high,
                phase: .approach,
                reason: "BGR close-range live approach"
            )
        }

        return LiveEtaResult(
            etaMinutes: rawEta,
            confidence: aircraft.speedKnots == nil ? .low : .medium,
            phase: .enroute,
            reason: "Normal live distance/speed ETA"
        )
    }

    /// Miles left to fly to the runway in use, and the speed down the last ones.
    /// The runway comes from this plane once it's lined up, then from the last
    /// plane seen landing, then from the wind.
    private func approachPath(
        for aircraft: Aircraft,
        at coordinate: CLLocationCoordinate2D,
        distanceNM: Double
    ) -> (miles: Double, finalKnots: Double) {
        let now = Date()
        let track = aircraft.movementBearingDegrees ?? aircraft.displayHeading
        let report = weather.report
        let windDirection = report?.windIsVariable == true ? nil : report?.windDirection

        let linedUp = distanceNM <= 10
            ? BGRApproachGeometry.runwayAligned(coordinate: coordinate, trackDegrees: track)
            : nil
        if let linedUp { RadarArrivalLog.shared.noteRunway(linedUp.name, now: now) }
        let recent = RadarArrivalLog.shared.recentRunway(now: now)
        let runway = linedUp
            ?? BGRApproachGeometry.runways.first { $0.name == recent }
            ?? BGRApproachGeometry.runwayIntoWind(direction: windDirection, speedKnots: report?.windSpeedKnots)

        // Calm and nobody landing: expect whichever end is quicker to reach.
        let options = runway.map { [$0] } ?? BGRApproachGeometry.runways
        let miles = options.map {
            LandingEstimate.milesToFly(
                latitude: coordinate.latitude, longitude: coordinate.longitude, trackDegrees: track,
                airportLatitude: BGRApproachGeometry.airport.latitude,
                airportLongitude: BGRApproachGeometry.airport.longitude,
                runwayCourse: $0.trueHeading
            )
        }.min() ?? distanceNM
        let finalKnots = runway.map {
            LandingEstimate.finalSpeed(
                runwayCourse: $0.trueHeading, windDirection: windDirection, windKnots: report?.windSpeedKnots
            )
        } ?? LandingEstimate.approachKnots
        return (miles, finalKnots)
    }

    private func adjustedLiveProgress(
        _ rawProgress: Double,
        phase: LiveArrivalPhase,
        distanceToDestinationNM: Double
    ) -> Double {
        var progress = min(max(rawProgress, 0), 1)

        if phase == .landed || phase == .landing {
            return 1
        }

        if distanceToDestinationNM <= 5 {
            progress = max(progress, 0.95)
        } else if distanceToDestinationNM <= 10 {
            progress = max(progress, 0.90)
        }

        return progress
    }

    private func liveStatusText(
        phase: LiveArrivalPhase,
        etaMinutes: Int?,
        trackKey: String,
        now: Date
    ) -> String {
        let minutes = max(etaMinutes ?? 1, 1)

        switch phase {
        case .stale:
            return "Tracking stale"
        case .enroute:
            return minutes == 1 ? "Arriving in 1m" : "Arriving in \(minutes)m"
        case .approach:
            return "Approach • \(minutes)m"
        case .finalApproach:
            return "Final • \(minutes)m"
        case .landing:
            return "Landing now"
        case .landed:
            let landedAt = RadarArrivalLog.shared[vm.trackID].landedAt ?? now
            return "Landed \(formatAirportTime(landedAt))"
        }
    }

    // ------------------------------------------------------------
    // MARK: Ramp arrival (stage, best times, direction)
    // ------------------------------------------------------------
    private func rampPhase(_ phase: LiveArrivalPhase) -> RampLiveInput.Phase {
        switch phase {
        case .stale:         return .stale
        case .enroute:       return .enroute
        case .approach:      return .approach
        case .finalApproach: return .finalApproach
        case .landing:       return .landing
        case .landed:        return .landed
        }
    }

    /// When the airline sites say it touched down, for a plane already parked
    /// when the app first saw it.
    private func publishedLandingTime() -> Date? {
        if let known = flightStatsEstimate {
            return known.isRunwayTime ? known.time : known.time.addingTimeInterval(-RampArrivalPlanner.typicalTaxi)
        }
        return vm.arrivalTargetDate()?.addingTimeInterval(-RampArrivalPlanner.typicalTaxi)
    }

    private func rampSnapshot(now: Date, liveArrival: LiveArrivalMetrics?) -> RampArrivalSnapshot {
        let boardTime = vm.arrivalTargetDate()
        let revised = vm.dateWithTime(flight.remarks, on: flight.date) != nil
        let trackKey = "\(vm.trackID)_\(matchedAircraft?.icao24 ?? "none")"

        let snapshot = RampArrivalPlanner.plan(
            now: now,
            live: liveArrival?.rampInput,
            lastRadar: RadarArrivalLog.shared[vm.trackID].estimate(now: now),
            flightStats: flightStatsEstimate,
            boardTime: boardTime,
            boardTimeIsRevised: revised,
            remarks: flight.remarks,
            gate: gateDetailForThisFlight(),
            isCancelled: vm.isCancelled,
            isAirborneBySchedule: vm.state(now: now) == .inFlight,
            windDirection: weather.report?.windIsVariable == true ? nil : weather.report?.windDirection,
            windSpeedKnots: weather.report?.windSpeedKnots,
            rememberedRunway: liveArrivalSmoothing.rememberedRunway
        )
        liveArrivalSmoothing.rememberRunway(
            trackKey: trackKey,
            name: snapshot.runway,
            confirmed: snapshot.runwayConfirmed
        )
        return snapshot
    }

    private func rampColor(for stage: ArrivalStage) -> Color {
        switch stage {
        case .scheduled, .enroute: return AppTheme.accent
        case .approaching:         return AppTheme.warning
        case .finalApproach:       return AppTheme.danger
        case .landed, .taxiing:    return AppTheme.positive
        case .atGate:              return AppTheme.positive
        case .cancelled:           return AppTheme.danger
        }
    }

    private func isLanded(
        aircraft: Aircraft,
        coordinate: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        distanceToDestinationNM: Double
    ) -> Bool {
        // The transponder says which it is; altitude alone called a plane
        // crossing the fence "landed".
        if let onGround = aircraft.isOnGround {
            // Some keep saying "airborne" while they roll out, but no airliner
            // flies this slowly.
            let isRolling = (aircraft.speedKnots ?? .greatestFiniteMagnitude) < 60
            return (onGround || isRolling) && distanceToDestinationNM <= 2.5
        }
        let nearAirport = distanceToDestinationNM <= 1.5
        let speed = aircraft.speedKnots ?? 0
        let slowEnough = speed <= 80
        let altitudeFeet = aircraft.altitude.map(metersToFeet)
        let nearElevation = altitudeFeet.map { abs($0 - 192) <= 350 } ?? false
        let insideAirportArea = distance(from: coordinate, to: destination) <= nauticalMiles(1.5)

        return nearAirport && insideAirportArea && (slowEnough || nearElevation)
    }

    private func isLandingNow(aircraft: Aircraft, distanceToDestinationNM: Double) -> Bool {
        let altitudeFeet = aircraft.altitude.map(metersToFeet) ?? .greatestFiniteMagnitude
        let speed = aircraft.speedKnots ?? .greatestFiniteMagnitude
        return distanceToDestinationNM <= 1.5 && (altitudeFeet <= 1_000 || speed <= 130)
    }

    private func taxiEtaResult(
        aircraft: Aircraft,
        trackKey: String,
        now: Date,
        trackerAge: TimeInterval
    ) -> TaxiEtaResult {
        func finish(_ result: TaxiEtaResult) -> TaxiEtaResult {
            logTaxiEta(result, aircraft: aircraft, now: now, trackerAge: trackerAge)
            return result
        }

        guard let airport = AirportProfileStore.profile(for: "BGR") else {
            return finish(TaxiEtaResult(
                secondsRemaining: nil,
                distanceMeters: 0,
                gateName: nil,
                confidence: .low,
                reason: "No airport profile available",
                statusText: trackerAge > 90 ? "Taxi update delayed" : "Taxiing to gate"
            ))
        }

        let assignedGateName = gateDetailForThisFlight()
        let realCoordinate = aircraft.realCoordinate ?? aircraft.coordinate
        let predictedCoordinate = predictedTaxiCoordinate(
            from: realCoordinate,
            headingDegrees: aircraft.displayHeading,
            speedKnots: aircraft.speedKnots,
            elapsedSeconds: min(max(trackerAge, 0), 90),
            gateCoordinate: airport.referenceCoordinate
        )

        let assignedGate = airport.gate(named: assignedGateName)
        guard let gate = assignedGate ?? nearestGate(to: predictedCoordinate, in: airport) else {
            return finish(TaxiEtaResult(
                secondsRemaining: nil,
                distanceMeters: distance(from: predictedCoordinate, to: airport.referenceCoordinate),
                gateName: nil,
                confidence: .low,
                reason: "No BGR gate coordinate matched",
                statusText: trackerAge > 90 ? "Taxi update delayed" : "Taxiing to gate"
            ))
        }

        let etaCoordinate = predictedTaxiCoordinate(
            from: realCoordinate,
            headingDegrees: aircraft.displayHeading,
            speedKnots: aircraft.speedKnots,
            elapsedSeconds: min(max(trackerAge, 0), 90),
            gateCoordinate: gate.coordinate
        )
        let straightDistanceMeters = distance(from: etaCoordinate, to: gate.coordinate)
        let gateWasAssigned = assignedGate != nil
        let gateLabel = gateWasAssigned ? gate.name : "terminal"

        if isAtGate(
            aircraft: aircraft,
            gate: gate,
            estimatedCoordinate: etaCoordinate,
            trackerAge: trackerAge
        ) {
            return finish(TaxiEtaResult(
                secondsRemaining: 0,
                distanceMeters: straightDistanceMeters,
                gateName: gate.name,
                confidence: gateWasAssigned ? .high : .medium,
                reason: "Aircraft is close to gate and stopped or nearly stopped",
                statusText: gateWasAssigned ? "At \(gate.name)" : "At terminal"
            ))
        }

        if trackerAge > 90 {
            let staleStatus = straightDistanceMeters < 250
                ? "Taxi update delayed • near \(gateLabel)"
                : "Taxi update delayed • \(gateLabel)"
            return finish(TaxiEtaResult(
                secondsRemaining: nil,
                distanceMeters: straightDistanceMeters,
                gateName: gate.name,
                confidence: .stale,
                reason: "Tracker data is older than 90 seconds during taxi",
                statusText: staleStatus
            ))
        }

        let taxiDistanceMeters = simpleTaxiDistanceMeters(
            aircraftCoordinate: etaCoordinate,
            gateCoordinate: gate.coordinate
        )
        let taxiSpeedMps = taxiSpeedMetersPerSecond(
            aircraft: aircraft,
            distanceMeters: taxiDistanceMeters
        )
        let rawSeconds = taxiDistanceMeters / max(taxiSpeedMps, 1.0)
        let clampedSeconds = clampTaxiEta(
            seconds: rawSeconds,
            distanceMeters: straightDistanceMeters
        )
        let smoothedSeconds = liveArrivalSmoothing.smoothTaxiEta(
            trackKey: trackKey,
            newSeconds: clampedSeconds,
            trackerAge: trackerAge,
            now: now
        )

        return finish(TaxiEtaResult(
            secondsRemaining: smoothedSeconds,
            distanceMeters: straightDistanceMeters,
            gateName: gate.name,
            confidence: gateWasAssigned ? .high : .medium,
            reason: gateWasAssigned
                ? "Calculated from current aircraft position to assigned gate"
                : "Calculated from current aircraft position to nearest BGR gate",
            statusText: taxiStatusText(
                gateLabel: gateLabel,
                secondsRemaining: smoothedSeconds,
                distanceMeters: straightDistanceMeters
            )
        ))
    }

    private func nearestGate(to coordinate: CLLocationCoordinate2D, in airport: AirportProfile) -> AirportGate? {
        airport.gates.min {
            distance(from: coordinate, to: $0.coordinate) < distance(from: coordinate, to: $1.coordinate)
        }
    }

    private func simpleTaxiDistanceMeters(
        aircraftCoordinate: CLLocationCoordinate2D,
        gateCoordinate: CLLocationCoordinate2D
    ) -> Double {
        distance(from: aircraftCoordinate, to: gateCoordinate) * 1.35
    }

    private func taxiSpeedMetersPerSecond(aircraft: Aircraft, distanceMeters: Double) -> Double {
        if let speedKnots = aircraft.speedKnots,
           speedKnots >= 3,
           speedKnots <= 35 {
            return speedKnots * 0.514444
        }

        if distanceMeters < 250 {
            return 3.0
        }

        if distanceMeters < 800 {
            return 5.0
        }

        return 7.0
    }

    private func clampTaxiEta(seconds: Double, distanceMeters: Double) -> Double {
        if distanceMeters < 75 {
            return 0
        }

        if distanceMeters < 150 {
            return min(seconds, 60)
        }

        if distanceMeters < 400 {
            return min(max(seconds, 60), 180)
        }

        return min(max(seconds, 120), 600)
    }

    private func isAtGate(
        aircraft: Aircraft,
        gate: AirportGate,
        estimatedCoordinate: CLLocationCoordinate2D,
        trackerAge: TimeInterval
    ) -> Bool {
        let distanceToGate = distance(from: estimatedCoordinate, to: gate.coordinate)
        let closeToGate = distanceToGate < 120
        let stoppedOrSlow = aircraft.speedKnots.map { $0 < 3 } ?? (trackerAge > 60)

        if closeToGate && stoppedOrSlow {
            return true
        }

        return distanceToGate < 150 && aircraft.speedKnots == nil && trackerAge > 120
    }

    private func predictedTaxiCoordinate(
        from coordinate: CLLocationCoordinate2D,
        headingDegrees: Double?,
        speedKnots: Double?,
        elapsedSeconds: TimeInterval,
        gateCoordinate: CLLocationCoordinate2D
    ) -> CLLocationCoordinate2D {
        guard elapsedSeconds > 2,
              let speedKnots,
              speedKnots >= 3,
              speedKnots <= 35 else {
            return coordinate
        }

        let distanceToGate = distance(from: coordinate, to: gateCoordinate)
        guard distanceToGate > 20 else { return coordinate }

        let gateBearing = bearingDegrees(from: coordinate, to: gateCoordinate)
        let taxiBearing: Double
        if let headingDegrees,
           abs(shortestAngleDelta(from: headingDegrees, to: gateBearing)) <= 110 {
            taxiBearing = headingDegrees
        } else {
            taxiBearing = gateBearing
        }

        let travelMeters = min(speedKnots * 0.514444 * elapsedSeconds, distanceToGate * 0.85)
        return self.coordinate(
            from: coordinate,
            bearingDegrees: taxiBearing,
            distanceMeters: travelMeters
        )
    }

    private func coordinate(
        from start: CLLocationCoordinate2D,
        bearingDegrees: Double,
        distanceMeters: Double
    ) -> CLLocationCoordinate2D {
        let earthRadiusMeters = 6_371_000.0
        let bearing = bearingDegrees * .pi / 180
        let startLatitude = start.latitude * .pi / 180
        let startLongitude = start.longitude * .pi / 180
        let angularDistance = distanceMeters / earthRadiusMeters

        let latitude = asin(
            sin(startLatitude) * cos(angularDistance) +
            cos(startLatitude) * sin(angularDistance) * cos(bearing)
        )
        let longitude = startLongitude + atan2(
            sin(bearing) * sin(angularDistance) * cos(startLatitude),
            cos(angularDistance) - sin(startLatitude) * sin(latitude)
        )

        return CLLocationCoordinate2D(
            latitude: latitude * 180 / .pi,
            longitude: longitude * 180 / .pi
        )
    }

    private func taxiStatusText(
        gateLabel: String,
        secondsRemaining: Double,
        distanceMeters: Double
    ) -> String {
        if secondsRemaining <= 0 || distanceMeters < 75 {
            return gateLabel == "terminal" ? "At terminal" : "At \(gateLabel)"
        }

        if distanceMeters < 150 {
            return "Approaching \(gateLabel) • <1m"
        }

        return "Taxiing to \(gateLabel) • \(formatTaxiMinutes(secondsRemaining))"
    }

    private func formatTaxiMinutes(_ seconds: Double) -> String {
        let minutes = max(1, Int(ceil(seconds / 60)))
        return minutes == 1 ? "1m" : "\(minutes)m"
    }

    private func logTaxiEta(
        _ result: TaxiEtaResult,
        aircraft: Aircraft,
        now: Date,
        trackerAge: TimeInterval
    ) {
        let flightLabel = "\(vm.shortAirline)\(flight.flightNumber)"
        let etaLabel = result.secondsRemaining.map { String(format: "%.1fm", $0 / 60) } ?? "nil"
        let speedLabel = aircraft.speedKnots.map { "\(Int(round($0)))kt" } ?? "unknown"
        let gateLabel = result.gateName ?? "unknown"
        let signature = [
            flightLabel,
            result.statusText,
            "\(Int(round(result.distanceMeters)))",
            etaLabel,
            result.confidence.rawValue
        ].joined(separator: "|")

        guard liveArrivalSmoothing.shouldLogTaxi(signature: signature, now: now) else {
            return
        }

        let source = trackerAge > 3 ? "predicted_position" : "live_position"
        print("[TaxiETA] flight=\(flightLabel) phase=taxiing gate=\(gateLabel) distanceToGate=\(Int(round(result.distanceMeters)))m speed=\(speedLabel) eta=\(etaLabel) source=\(source) trackerAge=\(Int(round(trackerAge)))s confidence=\(result.confidence.rawValue) reason=\(result.reason)")
    }

    private func isApproachingDestination(
        aircraft: Aircraft,
        from coordinate: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) -> Bool {
        guard let heading = aircraft.displayHeading else {
            return true
        }

        let bearing = bearingDegrees(from: coordinate, to: destination)
        return abs(shortestAngleDelta(from: heading, to: bearing)) <= 75
    }

    private func trackerAge(for aircraft: Aircraft, now: Date) -> TimeInterval {
        if let measured = aircraft.positionTimestamp {
            return max(0, now.timeIntervalSince(measured))
        }
        return max(0, now.timeIntervalSince(aircraft.lastSeen)) + max(0, aircraft.lastPositionAge ?? 0)
    }

    /// A plane matched by its tail number may still be flying the trip before
    /// this one. Its callsign says so, unless it's plainly on the way here.
    private func isFlyingAnotherFlight(
        _ aircraft: Aircraft,
        at position: CLLocationCoordinate2D,
        origin: CLLocationCoordinate2D
    ) -> Bool {
        guard aircraft.isOnGround != true,
              let callsign = aircraft.callsign, !callsign.isEmpty,
              !expectedCallsigns.contains(callsign.uppercased()) else { return false }
        let whole = distance(from: origin, to: .bgr)
        let viaPlane = distance(from: origin, to: position) + distance(from: position, to: .bgr)
        let onTheWay = viaPlane <= whole * 1.2 + nauticalMiles(20)
        return !(onTheWay && isApproachingDestination(aircraft: aircraft, from: position, to: .bgr))
    }

    /// Takeoff to landing on this route: what it usually takes, else worked out.
    private func usualFlightTime(distanceNM: Double) -> TimeInterval {
        vm.usualRoute?.airMinutes.map { TimeInterval($0 * 60) } ?? LandingEstimate.seconds(
            distanceNM: distanceNM, speedKnots: nil, altitudeFeet: nil, verticalRateFPM: nil
        )
    }

    /// Gate to takeoff at this flight's origin.
    private var usualTaxiOut: TimeInterval {
        vm.usualRoute?.taxiOutMinutes.map { TimeInterval($0 * 60) } ?? RadarArrivalMemory.taxiOutTime
    }

    /// Remembers when a plane still on its earlier trip reaches this flight's
    /// origin, because this flight can't leave before then.
    private func noteEarlierTrip(
        _ aircraft: Aircraft,
        at position: CLLocationCoordinate2D,
        origin: CLLocationCoordinate2D,
        now: Date
    ) {
        guard trackerAge(for: aircraft, now: now) <= 90,
              isApproachingDestination(aircraft: aircraft, from: position, to: origin) else { return }
        RadarArrivalLog.shared[vm.trackID].noteFlyingToOrigin(
            timeToOrigin: LandingEstimate.seconds(
                distanceNM: distance(from: position, to: origin) / 1852,
                speedKnots: aircraft.speedKnots,
                altitudeFeet: aircraft.altitude.map(metersToFeet),
                verticalRateFPM: aircraft.verticalRateFPM
            ),
            flightTime: usualFlightTime(distanceNM: distance(from: origin, to: .bgr) / 1852),
            taxiOut: usualTaxiOut,
            now: now
        )
    }

    private func logArrivalCard(
        _ metrics: LiveArrivalMetrics,
        aircraft: Aircraft,
        oldProgress: Double?,
        now: Date
    ) {
        let progressPercent = Int(round(metrics.progress * 100))
        let oldProgressLabel = oldProgress.map { "\(Int(round($0 * 100)))" } ?? "nil"
        let estimatedArrival = metrics.etaMinutes
            .map { formatAirportTime(now.addingTimeInterval(TimeInterval($0 * 60))) }
            ?? vm.arrivalTargetDate().map(formatAirportTime)
            ?? "unknown"
        let distanceLabel = metrics.distanceToDestinationNM
            .map { String(format: "%.1fNM", $0) }
            ?? "unknown"
        let altitudeLabel = aircraft.altitude
            .map { "\(Int(round(metersToFeet($0))))ft" }
            ?? "unknown"
        let speedLabel = aircraft.speedKnots
            .map { "\(Int(round($0)))kt" }
            ?? "unknown"
        let headingLabel = aircraft.displayHeading
            .map { "\(Int(round($0)))" }
            ?? "unknown"
        let ageLabel = "\(Int(round(trackerAge(for: aircraft, now: now))))s"
        let signature = [
            "\(vm.shortAirline)\(flight.flightNumber)",
            metrics.statusText,
            "\(progressPercent)",
            metrics.phase.rawValue,
            "\(metrics.etaMinutes ?? -1)"
        ].joined(separator: "|")

        if liveArrivalSmoothing.shouldLog(signature: signature, now: now) {
            print("[ArrivalCard] \(vm.shortAirline)\(flight.flightNumber) schedule=\(flight.time) estimated=\(estimatedArrival) shown=\(metrics.statusText) progress=\(progressPercent) oldProgress=\(oldProgressLabel) distance=\(distanceLabel) altitude=\(altitudeLabel) speed=\(speedLabel) heading=\(headingLabel) trackerAge=\(ageLabel) phase=\(metrics.phase.rawValue) confidence=\(metrics.confidence.rawValue) reason=\(metrics.reason)")
        }

        if metrics.phase != .stale,
           let distanceToDestinationNM = metrics.distanceToDestinationNM,
           let etaMinutes = metrics.etaMinutes,
           distanceToDestinationNM <= 10,
           etaMinutes > 10 {
            print("[ETA BUG] Flight is close to BGR but displayed ETA is too high. flight=\(vm.shortAirline)\(flight.flightNumber) distance=\(distanceLabel) eta=\(etaMinutes)m")
        }
    }

    private func inferredWindow(now: Date, progress: Double, target: Date?) -> (start: Date, end: Date)? {
        guard let end = target else { return nil }

        let clamped = min(max(progress, 0), 1)
        if clamped <= 0 {
            return (start: now, end: end)
        }

        if clamped >= 0.999 {
            let fallback = vm.routeDuration() ?? (70 * 60)
            return (start: end.addingTimeInterval(-fallback), end: end)
        }

        let remaining = max(0, end.timeIntervalSince(now))
        let elapsed = remaining * (clamped / max(1 - clamped, 0.01))
        return (start: now.addingTimeInterval(-elapsed), end: end)
    }

    private func bearingDegrees(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let startLat = start.latitude * .pi / 180
        let startLon = start.longitude * .pi / 180
        let endLat = end.latitude * .pi / 180
        let endLon = end.longitude * .pi / 180
        let deltaLon = endLon - startLon
        let y = sin(deltaLon) * cos(endLat)
        let x = cos(startLat) * sin(endLat) - sin(startLat) * cos(endLat) * cos(deltaLon)
        return normalizedDegrees((atan2(y, x) * 180 / .pi))
    }

    private func shortestAngleDelta(from old: Double, to new: Double) -> Double {
        var delta = (new - old).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    private func normalizedDegrees(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }

    private func metersToFeet(_ meters: Double) -> Double {
        meters / 0.3048
    }

    private func clamp(_ value: Int, min minimum: Int, max maximum: Int) -> Int {
        Swift.min(Swift.max(value, minimum), maximum)
    }

    private func formatAirportTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        formatter.dateFormat = "h:mma"
        return formatter.string(from: date)
            .replacingOccurrences(of: "AM", with: "A")
            .replacingOccurrences(of: "PM", with: "P")
    }

    private func distance(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: from.latitude, longitude: from.longitude)
            .distance(from: CLLocation(latitude: to.latitude, longitude: to.longitude))
    }

    private func nauticalMiles(_ value: Double) -> Double {
        value * 1852
    }

    private func feet(_ value: Double) -> Double {
        value * 0.3048
    }
}

// ------------------------------------------------------------
// MARK: Ramp arrival strip (stage, direction, runway, best times)
// ------------------------------------------------------------
private struct RampArrivalStrip: View {
    let snapshot: RampArrivalSnapshot
    let now: Date
    let color: Color

    private static let steps: [(stage: ArrivalStage, label: String)] = [
        (.approaching, "10 min"),
        (.finalApproach, "Final"),
        (.landed, "Landed"),
        (.taxiing, "Taxi"),
        (.atGate, "Gate")
    ]

    private var currentStep: Int {
        switch snapshot.stage {
        case .approaching:   return 0
        case .finalApproach: return 1
        case .landed:        return 2
        case .taxiing:       return 3
        case .atGate:        return 4
        default:             return -1
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {

            // Stage + where it's coming from
            HStack(spacing: 6) {
                Label(snapshot.stage.title, systemImage: snapshot.stage.symbol)
                    .font(.caption.bold())
                    .foregroundColor(color)
                    .lineLimit(1)

                if let from = snapshot.approachFrom {
                    chip("From \(from)")
                }
                if let runway = snapshot.runway {
                    chip(snapshot.runwayConfirmed ? "RWY \(runway)" : "RWY \(runway)?")
                }
                Spacer(minLength: 0)
            }

            // Best times
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if let landing = snapshot.landingTime {
                    timeItem(
                        title: snapshot.stage.isAirborne ? "Lands" : "Landed",
                        date: landing,
                        showCountdown: snapshot.stage.isAirborne
                    )
                }
                if let gateTime = snapshot.gateTime, snapshot.stage != .atGate {
                    timeItem(
                        title: snapshot.gateLabel == "gate" ? "At gate" : snapshot.gateLabel,
                        date: gateTime,
                        showCountdown: true
                    )
                }
                Spacer(minLength: 0)
                Text(snapshot.source.rawValue)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }

            // Approach → final → landed → taxi → gate
            HStack(spacing: 4) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    VStack(spacing: 2) {
                        Capsule()
                            .fill(index <= currentStep ? color : Color.secondary.opacity(0.2))
                            .frame(height: 4)
                        Text(localizing: step.label)
                            // Was a fixed 9pt that never grew with the user's text size.
                            .font(.caption2.weight(index == currentStep ? .bold : .regular))
                            .foregroundColor(index == currentStep ? color : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func chip(_ text: String) -> some View {
        Text(localizing: text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(AppTheme.subtleFill)
            .clipShape(Capsule())
            .lineLimit(1)
    }

    private func timeItem(title: String, date: Date, showCountdown: Bool) -> some View {
        let clock = RampArrivalPlanner.airportTime(date)
        // Hours away, "(439m)" says little and pushed the time itself out of view.
        let isSoon = date > now && date.timeIntervalSince(now) < 2 * 3600
        let countdown = isSoon ? RampArrivalPlanner.minutesText(until: date, now: now) : nil
        return HStack(spacing: 3) {
            Text(localizing: title)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
            Text(clock)
                .font(.caption.bold())
                .monospacedDigit()
                .fixedSize()
            if showCountdown, let countdown {
                Text("(\(countdown))")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
    }
}
