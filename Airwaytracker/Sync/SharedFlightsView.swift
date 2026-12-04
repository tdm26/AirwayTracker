//
//  SharedFlightsView.swift
//  Airwaytracker
//
//  "Shared Flights": the flights you track on any of your devices, the flights
//  your friends are tracking, and your share code.
//

import SwiftUI
import MapKit
import UIKit

struct SharedFlightsView: View {
    @ObservedObject private var store = TrackedFlightsStore.shared

    @State private var codeToFollow = ""
    @State private var showChangeCodeConfirm = false
    @State private var didCopyCode = false
    @FocusState private var codeFieldFocused: Bool

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                    if let error = store.lastError {
                        InlineNotice(text: error)
                            .onTapGesture { store.lastError = nil }
                    }

                    myFlightsSection
                    friendsFlightsSection
                    shareCodeSection
                    followSection
                    peopleSection
                }
                .padding(AppTheme.screenPadding)
            }
            .refreshable {
                // Listeners keep data live; this just reconnects if sign-in changed.
                await store.start()
            }
        }
        .navigationTitle("Shared Flights")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            store.start()
            Task { await store.ensureShareCode() }
        }
        .confirmationDialog(
            "Change your share code?",
            isPresented: $showChangeCodeConfirm,
            titleVisibility: .visible
        ) {
            Button("Change Code", role: .destructive) {
                Task { await store.regenerateShareCode() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everyone following you will stop seeing your flights until you send them the new code.")
        }
    }

    // MARK: Sections

    private var myFlightsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Your Tracked Flights", systemImage: "dot.radiowaves.left.and.right")

            if store.myFlights.isEmpty {
                emptyCard(
                    icon: "airplane",
                    text: "Tap Track on any flight in the Bangor flight board. It will show up here on all your devices."
                )
            } else {
                ForEach(store.myFlights) { record in
                    TrackedFlightCard(record: record, showsOwner: false)
                }
            }
        }
    }

    private var friendsFlightsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Friends' Flights", systemImage: "person.2.fill")

            if store.following.isEmpty {
                emptyCard(
                    icon: "person.badge.plus",
                    text: "Enter a friend's share code below to see the flights they're tracking."
                )
            } else if store.friendsFlights.isEmpty {
                emptyCard(icon: "moon.zzz", text: "None of the people you follow are tracking a flight right now.")
            } else {
                ForEach(store.friendsFlights) { record in
                    TrackedFlightCard(record: record, showsOwner: true)
                }
            }
        }
    }

    private var shareCodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Your Share Code", systemImage: "qrcode")

            VStack(alignment: .leading, spacing: 12) {
                Text("Anyone with this code can follow the flights you track. They can't change anything.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)

                HStack {
                    if let code = store.shareCode {
                        Text(code)
                            .font(.system(.title, design: .monospaced).weight(.bold))
                            .tracking(4)
                            .foregroundStyle(AppTheme.primaryText)
                            .textSelection(.enabled)
                    } else if store.isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Button("Create code") {
                            Task { await store.ensureShareCode() }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Spacer()

                    if let code = store.shareCode {
                        Button {
                            UIPasteboard.general.string = code
                            didCopyCode = true
                            Task {
                                try? await Task.sleep(for: .seconds(2))
                                didCopyCode = false
                            }
                        } label: {
                            Image(systemName: didCopyCode ? "checkmark" : "doc.on.doc")
                        }
                        .accessibilityLabel("Copy share code")

                        ShareLink(
                            item: "Follow my flights on Airwaytracker with code \(code)",
                            subject: Text("My Airwaytracker share code")
                        ) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Send share code")
                    }
                }
                .font(.title3)
                .tint(AppTheme.accent)

                if store.shareCode != nil {
                    Button("Change code and remove followers", role: .destructive) {
                        showChangeCodeConfirm = true
                    }
                    .font(.footnote)
                    .disabled(store.isWorking)
                }
            }
            .glassCard()
        }
    }

    private var followSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Follow a Friend", systemImage: "person.crop.circle.badge.plus")

            HStack(spacing: 10) {
                TextField("", text: $codeToFollow, prompt: Text("Share code").foregroundColor(AppTheme.tertiaryText))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(AppTheme.primaryText)
                    .focused($codeFieldFocused)
                    .submitLabel(.go)
                    .onSubmit(follow)

                Button("Follow", action: follow)
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                    .disabled(TrackedFlightsStore.normalizeCode(codeToFollow).isEmpty || store.isWorking)
            }
            .glassCard(padding: 12)
        }
    }

    @ViewBuilder
    private var peopleSection: some View {
        if !store.following.isEmpty || !store.followers.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("People", systemImage: "person.3.fill")

                VStack(spacing: 0) {
                    ForEach(store.following) { person in
                        personRow(
                            name: person.name,
                            detail: store.unavailableFriends.contains(person.id)
                                ? "Stopped sharing with you"
                                : "You follow",
                            actionTitle: "Unfollow"
                        ) {
                            Task { await store.unfollow(person) }
                        }
                    }
                    ForEach(store.followers) { follower in
                        personRow(name: follower.name, detail: "Follows you", actionTitle: "Remove") {
                            Task { await store.removeFollower(follower) }
                        }
                    }
                }
                .glassCard(padding: 4)
            }
        }
    }

    // MARK: Helpers

    private func follow() {
        codeFieldFocused = false
        let code = codeToFollow
        Task {
            if await store.follow(code: code) {
                codeToFollow = ""
            }
        }
    }

    private func personRow(name: String, detail: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: "person.crop.circle.fill")
                .font(.title2)
                .foregroundStyle(AppTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .foregroundStyle(AppTheme.primaryText)
                Text(localizing: detail)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            Spacer()
            Button(actionTitle, role: .destructive, action: action)
                .font(.footnote)
                .buttonStyle(.borderless)
        }
        .padding(12)
    }

    private func emptyCard(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(AppTheme.tertiaryText)
            Text(localizing: text)
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .glassCard()
    }
}

// MARK: - Card

struct TrackedFlightCard: View {
    let record: TrackedFlightRecord
    let showsOwner: Bool

    @State private var showMap = false
    @State private var showShare = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    if showsOwner {
                        Text(record.ownerName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                    }
                    Text(record.displayFlightNumber)
                        .font(.headline)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("\(record.originCode) → \(record.destinationCode) · \(record.city)")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(record.scheduledTime)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.primaryText)
                    StatusPill(text: record.status.isEmpty ? "Tracking" : record.status, color: statusColor)
                }
            }

            FlightProgressBar(progress: record.progress, label: "\(Int(record.progress * 100))%")

            HStack(spacing: 14) {
                if let eta = record.eta {
                    detail(record.isArrival ? "ETA" : "ETD", eta.formatted(date: .omitted, time: .shortened))
                }
                if let gate = record.gate { detail("Gate", gate) }
                if let type = record.aircraftType { detail("Type", type) }
                if let tail = record.tailNumber { detail("Tail", tail) }
            }

            if record.hasLivePosition {
                Button {
                    showMap.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "location.north.fill")
                        Text(liveSummary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: showMap ? "chevron.up" : "map")
                    }
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                }
                .buttonStyle(.plain)

                if showMap, let lat = record.latitude, let lon = record.longitude {
                    let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                    Map(initialPosition: .region(MKCoordinateRegion(
                        center: coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 1.5, longitudeDelta: 1.5)
                    ))) {
                        Marker(record.displayFlightNumber, systemImage: "airplane", coordinate: coordinate)
                            .tint(AppTheme.accent)
                    }
                    .frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    // Re-center when a newer position arrives.
                    .id("\(lat),\(lon)")
                }
            }

            HStack {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(footerText(now: context.date))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                }
                Spacer()
                Button {
                    showShare = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.footnote)
                }
                .buttonStyle(.borderless)
                .tint(AppTheme.accent)
                .accessibilityLabel("Share flight")
            }
        }
        .glassCard()
        .sheet(isPresented: $showShare) {
            FlightShareSheet(info: FlightShareInfo(record: record))
        }
    }

    private var statusColor: Color {
        let s = record.status.uppercased()
        if s.contains("CANCEL") { return AppTheme.danger }
        if s.contains("LANDED") || s.contains("ARRIVED") || s.contains("DEPARTED") { return AppTheme.positive }
        if s.contains("DELAY") || s.contains("STALE") { return AppTheme.warning }
        return AppTheme.accent
    }

    private var liveSummary: String {
        var parts: [String] = []
        if let alt = record.altitudeFeet { parts.append(Units.altitude(feet: alt)) }
        if let speed = record.speedKnots { parts.append(Units.speed(knots: speed)) }
        if record.liveSources.count >= 2 {
            parts.append("\(record.liveSources.count) feeds agree")
        } else if let source = record.liveSources.first {
            parts.append(source)
        }
        return parts.isEmpty ? "Live position" : parts.joined(separator: " · ")
    }

    private func footerText(now: Date) -> String {
        let updated = "Updated \(record.updatedAt.relativeAgeText(now: now))"
        return record.deviceName.isEmpty ? updated : "\(updated) · from \(record.deviceName)"
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(localizing: title)
                .textCase(.uppercase)
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryText)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
        }
    }
}
