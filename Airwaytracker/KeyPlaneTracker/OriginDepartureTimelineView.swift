//
//  OriginDepartureTimelineView.swift
//  Airwaytracker
//
//  "From DCA" section of an inbound flight card: the gate it left from at
//  the origin, when it pushed back and taxied, when it took off, and the
//  rest of the trip to its gate at BGR, as a simple step list.
//

import SwiftUI

extension OriginDepartureSnapshot {
    /// Builds the timeline from whatever is known. Returns nil when there's
    /// nothing about the origin to show.
    static func build(
        departure: FlightStatsDepartureInfo?,
        trace: OriginTraceMilestones?,
        boardOrigin: RouteNetworkAirport?,
        ramp: RampArrivalSnapshot?,
        bgrGate: String?,
        now: Date
    ) -> OriginDepartureSnapshot? {
        let originCode = departure?.airportCode ?? boardOrigin?.code
        guard originCode != nil || departure != nil || trace != nil else { return nil }
        let originCity = departure?.airportCity ?? boardOrigin?.city
        let place = originCode ?? "origin"

        // Pushback: the trace's first roll, or FlightStats' actual gate departure.
        let fsPushback = (departure?.isRunwayTime == false) ? departure?.bestDeparture : nil
        let fsTakeoff = (departure?.isRunwayTime == true) ? departure?.bestDeparture : nil
        let pushbackActual = trace?.taxiStart ?? ((departure?.isActual == true) ? fsPushback : nil)
        let takeoffActual = trace?.takeoff ?? ((departure?.isActual == true) ? fsTakeoff : nil)

        let landedAtBGR: Bool = {
            if trace?.landing != nil { return true }
            guard let stage = ramp?.stage else { return false }
            return stage == .landed || stage == .taxiing || stage == .atGate
        }()
        let atBGRGate = ramp?.stage == .atGate
        // Ramp stages only count once radar sees the plane near BGR; "en route"
        // there can come from the schedule alone.
        let isAirborne = takeoffActual != nil || trace?.current == .airborne
            || ramp?.stage == .approaching || ramp?.stage == .finalApproach
        let isTaxiingOut = !isAirborne && !landedAtBGR && (trace?.current == .taxiing || pushbackActual != nil)

        var steps: [OriginTimelineStep] = []

        // 1. At the origin gate
        let gateTitle: String = {
            if let gate = departure?.gate {
                let terminal = departure?.terminal.map { " · Terminal \($0)" } ?? ""
                return "Gate \(gate) at \(place)\(terminal)"
            }
            return "At the gate in \(place)"
        }()
        let leftGate = isTaxiingOut || isAirborne || landedAtBGR
        steps.append(OriginTimelineStep(
            id: "origin-gate",
            title: gateTitle,
            detail: leftGate ? nil : "Scheduled to leave",
            time: departure?.scheduledDeparture,
            isEstimate: true,
            status: leftGate ? .done : .now
        ))

        // 2. Pushback and taxi out
        let pushbackTime = pushbackActual ?? fsPushback
        steps.append(OriginTimelineStep(
            id: "pushback",
            title: isTaxiingOut ? "Taxiing to the runway" : "Pushed back · taxi out",
            detail: pushbackActual == nil && pushbackTime != nil ? "Expected" : nil,
            time: pushbackTime,
            isEstimate: pushbackActual == nil,
            status: (isAirborne || landedAtBGR) ? .done : (isTaxiingOut ? .now : .upcoming)
        ))

        // 3. Takeoff
        steps.append(OriginTimelineStep(
            id: "takeoff",
            title: "Took off from \(place)",
            detail: nil,
            time: takeoffActual ?? fsTakeoff,
            isEstimate: takeoffActual == nil,
            status: (isAirborne || landedAtBGR) ? .done : .upcoming
        ))

        // 4. Landing at BGR
        let landingTime = trace?.landing ?? ramp?.landingTime
        steps.append(OriginTimelineStep(
            id: "landing",
            title: landedAtBGR ? "Landed at BGR" : "Lands at BGR",
            detail: (isAirborne && !landedAtBGR) ? "In the air" : nil,
            time: landingTime,
            isEstimate: !landedAtBGR,
            status: landedAtBGR ? .done : (isAirborne ? .now : .upcoming)
        ))

        // 5. Gate at BGR
        let gateLabel = RampArrivalPlanner.gateLabel(bgrGate ?? ramp?.gate)
        steps.append(OriginTimelineStep(
            id: "bgr-gate",
            title: gateLabel == "gate" ? "At the gate at BGR" : "\(gateLabel) at BGR",
            detail: nil,
            time: ramp?.gateTime,
            isEstimate: !atBGRGate,
            status: atBGRGate ? .done : (landedAtBGR ? .now : .upcoming)
        ))

        let taxiMinutes: Int? = {
            guard let start = pushbackActual, let takeoff = takeoffActual else { return nil }
            let minutes = Int((takeoff.timeIntervalSince(start) / 60).rounded())
            return (1...120).contains(minutes) ? minutes : nil
        }()

        var sources: [String] = []
        if departure != nil { sources.append("gate & schedule from FlightStats") }
        if trace?.taxiStart != nil || trace?.takeoff != nil { sources.append("taxi & takeoff from live ADS-B") }
        let note = sources.isEmpty ? "Origin from the arrivals board" : sources.joined(separator: ", ").capitalizedFirst

        return OriginDepartureSnapshot(
            originCode: originCode,
            originCity: originCity,
            originGate: departure?.gate,
            originTerminal: departure?.terminal,
            steps: steps,
            taxiMinutes: taxiMinutes,
            sourceNote: note
        )
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

struct OriginDepartureTimelineView: View {
    let snapshot: OriginDepartureSnapshot
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "airplane.departure")
                Text(headerText)
                    .font(.footnote.bold())
                Spacer()
                if let taxi = snapshot.taxiMinutes {
                    Text("Taxi \(taxi) min")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.gray.opacity(0.15), in: Capsule())
                }
            }
            .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(snapshot.steps.enumerated()), id: \.element.id) { index, step in
                    stepRow(step, isLast: index == snapshot.steps.count - 1)
                }
            }

            Text(snapshot.sourceNote)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var headerText: String {
        guard let code = snapshot.originCode else { return "From the origin" }
        if let city = snapshot.originCity, !city.isEmpty {
            return "From \(code) · \(city)"
        }
        return "From \(code)"
    }

    private func stepRow(_ step: OriginTimelineStep, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                dot(for: step.status)
                if !isLast {
                    Rectangle()
                        .fill(step.status == .done ? color.opacity(0.6) : Color.secondary.opacity(0.25))
                        .frame(width: 2)
                        .frame(minHeight: 18)
                }
            }
            .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                Text(step.title)
                    .font(.footnote.weight(step.status == .now ? .bold : .regular))
                    .foregroundStyle(step.status == .upcoming ? Color.secondary : Color.primary)
                if let detail = step.detail {
                    Text(localizing: detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if let time = step.time {
                Text((step.isEstimate ? "~" : "") + RampArrivalPlanner.airportTime(time))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(step.status == .upcoming ? Color.secondary : Color.primary)
            }
        }
    }

    @ViewBuilder
    private func dot(for status: OriginTimelineStep.Status) -> some View {
        switch status {
        case .done:
            Circle().fill(color).frame(width: 12, height: 12)
        case .now:
            Circle()
                .strokeBorder(color, lineWidth: 3)
                .background(Circle().fill(color.opacity(0.25)))
                .frame(width: 14, height: 14)
        case .upcoming:
            Circle()
                .strokeBorder(Color.secondary.opacity(0.5), lineWidth: 2)
                .frame(width: 12, height: 12)
        }
    }
}
