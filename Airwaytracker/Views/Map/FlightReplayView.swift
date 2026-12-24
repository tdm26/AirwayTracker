//
//  FlightReplayView.swift
//  Airwaytracker
//
//  Plays back a plane's flight so far: a small plane moves along the path
//  on a map, with altitude and speed graphs underneath. Press play, drag
//  the slider, or drag across a graph to jump to a moment.
//

import Charts
import MapKit
import SwiftUI

@MainActor
struct FlightReplayView: View {
    let icao24: String
    let title: String
    let subtitle: String?
    let model: AircraftModelDescriptor

    @ObservedObject private var historyService = FlightHistoryService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var replayTime: Date?
    @State private var isPlaying = false
    @State private var speed: ReplaySpeed = .x60
    @State private var followPlane = false
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var angle = MapCameraAngle()

    private var history: FlightHistory? { historyService.history(for: icao24) }
    private var loadState: FlightHistoryService.LoadState { historyService.state(for: icao24) }

    var body: some View {
        NavigationStack {
            Group {
                if let history {
                    replay(history)
                } else if loadState == .unavailable {
                    unavailableView
                } else {
                    ProgressView("Loading flight history…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            await historyService.load(icao24: icao24)
        }
        .task(id: isPlaying) {
            await playLoop()
        }
    }

    // MARK: - Replay screen

    @ViewBuilder
    private func replay(_ history: FlightHistory) -> some View {
        let time = clampedTime(in: history)
        let point = history.point(at: time)

        ScrollView {
            VStack(spacing: 14) {
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                replayMap(history, time: time, point: point)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                statsRow(point)

                controls(history, time: time)

                graphs(history, time: time)

                Text("Data from \(history.sourceName). Times are your phone's local time.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .onAppear {
            // Start at the beginning so "Play" shows the whole flight.
            if replayTime == nil { replayTime = history.startTime }
        }
    }

    private func replayMap(_ history: FlightHistory, time: Date, point: FlightHistoryPoint?) -> some View {
        let flownPoints: [FlightHistoryPoint] = history.points.filter { $0.time <= time } + (point.map { [$0] } ?? [])
        let flown: [CLLocationCoordinate2D] = flownPoints.map(\.coordinate)
        let flownAltitudes: [Double?] = flownPoints.map { point in
            point.altitudeFeet.map { $0 * 0.3048 }
        }

        return Map(position: $cameraPosition) {
            // Whole flight, faint, so you can see where it goes next.
            MapPolyline(coordinates: history.coordinates)
                .stroke(Color.gray.opacity(0.45), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

            // The part flown so far, colored by altitude like the main map.
            ForEach(FlightTrail.segments(
                coordinates: flown,
                altitudesMeters: flownAltitudes,
                currentPosition: nil,
                currentAltitudeMeters: nil
            )) { segment in
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(segment.color, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }

            if let point {
                Annotation("", coordinate: point.coordinate) {
                    AircraftSpriteView(
                        model: model,
                        headingDegrees: history.heading(at: time) - angle.heading,
                        camera: .map(pitchDegrees: angle.pitch)
                    )
                        .frame(width: 58, height: 58)
                        .shadow(color: .black.opacity(0.35), radius: 3, x: 0, y: 2)
                        .accessibilityElement()
                        .accessibilityLabel("Plane position")
                }
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .onMapCameraChange(frequency: .continuous) { context in
            let next = angle.following(context.camera)
            if next != angle { angle = next }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                followPlane.toggle()
                if !followPlane { cameraPosition = .automatic }
            } label: {
                Label(followPlane ? "Following" : "Follow plane", systemImage: followPlane ? "location.fill" : "location")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.thinMaterial, in: Capsule())
            }
            .padding(8)
        }
        .onChange(of: point?.coordinate.latitude) { _, _ in
            guard followPlane, let point else { return }
            cameraPosition = .camera(MapCamera(centerCoordinate: point.coordinate, distance: 60_000))
        }
    }

    private func statsRow(_ point: FlightHistoryPoint?) -> some View {
        HStack(spacing: 10) {
            statTile("Time", point.map { $0.time.formatted(date: .omitted, time: .shortened) } ?? "--")
            statTile("Altitude", altitudeText(point))
            statTile("Speed", point?.speedKnots.map { "\(Int($0.rounded())) kts" } ?? "--")
        }
    }

    private func statTile(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(localizing: label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func controls(_ history: FlightHistory, time: Date) -> some View {
        VStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { time.timeIntervalSince(history.startTime) },
                    set: { replayTime = history.startTime.addingTimeInterval($0) }
                ),
                in: 0...max(history.duration, 1)
            )
            .accessibilityLabel("Replay position")

            HStack {
                Text(history.startTime.formatted(date: .omitted, time: .shortened))
                Spacer()
                Text(history.endTime.formatted(date: .omitted, time: .shortened))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                Button {
                    replayTime = history.startTime
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .accessibilityLabel("Back to start")

                Button {
                    // Pressing play at the end starts over.
                    if !isPlaying, time >= history.endTime { replayTime = history.startTime }
                    isPlaying.toggle()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 44))
                }
                .accessibilityLabel(isPlaying ? "Pause" : "Play")

                Picker("Speed", selection: $speed) {
                    ForEach(ReplaySpeed.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
            }
            .font(.title3)
        }
    }

    private func graphs(_ history: FlightHistory, time: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Altitude (ft)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Chart {
                ForEach(history.points.filter { $0.altitudeFeet != nil }) { point in
                    AreaMark(x: .value("Time", point.time), y: .value("Altitude", point.altitudeFeet ?? 0))
                        .foregroundStyle(.blue.opacity(0.2))
                    LineMark(x: .value("Time", point.time), y: .value("Altitude", point.altitudeFeet ?? 0))
                        .foregroundStyle(.blue)
                }
                RuleMark(x: .value("Now", time))
                    .foregroundStyle(.red)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
            .frame(height: 110)
            .chartOverlay { proxy in scrubOverlay(proxy: proxy) }

            Text("Speed (kts)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Chart {
                ForEach(history.points.filter { $0.speedKnots != nil }) { point in
                    LineMark(x: .value("Time", point.time), y: .value("Speed", point.speedKnots ?? 0))
                        .foregroundStyle(.orange)
                }
                RuleMark(x: .value("Now", time))
                    .foregroundStyle(.red)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
            .frame(height: 90)
            .chartOverlay { proxy in scrubOverlay(proxy: proxy) }
        }
    }

    /// Drag across a graph to jump the replay to that moment.
    private func scrubOverlay(proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard let plotFrame = proxy.plotFrame else { return }
                            let x = value.location.x - geometry[plotFrame].origin.x
                            if let date: Date = proxy.value(atX: x) {
                                isPlaying = false
                                replayTime = date
                            }
                        }
                )
        }
    }

    private var unavailableView: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("No history for this flight yet")
                .font(.headline)
            Text("The free flight-history services don't have this plane's path right now. The trail on the map still shows where it's been since you opened the app.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Try Again") {
                Task { await historyService.load(icao24: icao24, force: true) }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Playback

    private func clampedTime(in history: FlightHistory) -> Date {
        let time = replayTime ?? history.startTime
        return min(max(time, history.startTime), history.endTime)
    }

    private func playLoop() async {
        guard isPlaying else { return }
        let tick: Double = 0.05
        while isPlaying, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(Int(tick * 1000)))
            guard let history else { continue }
            let next = clampedTime(in: history).addingTimeInterval(tick * speed.rawValue)
            if next >= history.endTime {
                replayTime = history.endTime
                isPlaying = false
            } else {
                replayTime = next
            }
        }
    }

    private func altitudeText(_ point: FlightHistoryPoint?) -> String {
        guard let point else { return "--" }
        if point.onGround { return "Ground" }
        guard let feet = point.altitudeFeet else { return "--" }
        return Units.altitude(feet: feet, roundTo100: true)
    }
}

/// How many seconds of flight play per real second.
enum ReplaySpeed: Double, CaseIterable, Identifiable {
    case x10 = 10
    case x60 = 60
    case x200 = 200

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .x10: return "10×"
        case .x60: return "60×"
        case .x200: return "200×"
        }
    }
}
