//
//  LogbookView.swift
//  Airwaytracker
//
//  Personal logbook: every flight you worked or flew, with stats.
//

import SwiftUI
import Charts

struct LogbookView: View {
    @ObservedObject private var store = LogbookStore.shared

    @State private var editing: LogbookEntry?
    @State private var roleFilter: LogbookEntry.Role?
    @State private var pendingDelete: LogbookEntry?

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                    if let error = store.lastError {
                        InlineNotice(text: error)
                            .onTapGesture { store.lastError = nil }
                    }

                    if store.entries.isEmpty {
                        emptyState
                    } else {
                        statsSection
                        chartSection
                        topListsSection
                        entriesSection
                    }
                }
                .padding(AppTheme.screenPadding)
            }
        }
        .navigationTitle("Logbook")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if !store.entries.isEmpty {
                    ShareLink(
                        item: store.csv(),
                        subject: Text("Airwaytracker logbook"),
                        preview: SharePreview("Logbook.csv")
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Export logbook")
                }
                Button {
                    editing = .blank()
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add flight")
            }
        }
        .onAppear { store.start() }
        .sheet(item: $editing) { entry in
            LogbookEditView(entry: entry, isNew: !store.contains(id: entry.id))
        }
        .confirmationDialog(
            "Delete this flight from your logbook?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let entry = pendingDelete { store.delete(entry) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    // MARK: Sections

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "book.pages")
                .font(.system(size: 44))
                .foregroundStyle(AppTheme.accent)
                .accessibilityHidden(true)
            Text("Your logbook is empty")
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
            Text("Open a flight on the Bangor board and tap Add to Logbook, or add one yourself with the + button.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
            Button {
                editing = .blank()
            } label: {
                Label("Add a Flight", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.accent)
        }
        .frame(maxWidth: .infinity)
        .glassCard(padding: 24)
    }

    private var statsSection: some View {
        let stats = store.stats
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Your Stats", systemImage: "chart.bar.fill")

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                statTile("Flights", "\(stats.total)", detail: "\(stats.worked) worked · \(stats.flown) flown")
                statTile("This Month", "\(stats.thisMonth)", detail: "\(stats.thisYear) this year")
                statTile("Miles", stats.totalMiles > 0 ? Int(stats.totalMiles.rounded()).formatted() : "—",
                         detail: "Known routes only")
                statTile("Hours", stats.totalMinutes > 0 ? String(format: "%.1f", Double(stats.totalMinutes) / 60) : "—",
                         detail: "\(stats.distinctAirports) airports · \(stats.distinctTails) tails")
            }
        }
    }

    private var chartSection: some View {
        let months = store.stats.lastTwelveMonths
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Last 12 Months", systemImage: "calendar")

            Chart(months) { month in
                BarMark(
                    x: .value("Month", month.start, unit: .month),
                    y: .value("Flights", month.count)
                )
                .foregroundStyle(AppTheme.accent.gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel().foregroundStyle(AppTheme.secondaryText)
                }
            }
            .frame(height: 160)
            .glassCard()
        }
    }

    @ViewBuilder
    private var topListsSection: some View {
        let stats = store.stats
        if !stats.topAircraft.isEmpty || !stats.topAirports.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                if !stats.topAircraft.isEmpty {
                    topList("Top Aircraft", stats.topAircraft)
                }
                if !stats.topAirports.isEmpty {
                    topList("Top Airports", stats.topAirports)
                }
            }
        }
    }

    private var entriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Flights", systemImage: "list.bullet") {
                Menu {
                    Button("All") { roleFilter = nil }
                    ForEach(LogbookEntry.Role.allCases) { role in
                        Button(role.title) { roleFilter = role }
                    }
                } label: {
                    Label(roleFilter?.title ?? "All", systemImage: "line.3.horizontal.decrease.circle")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.accent)
                }
            }

            let filtered = store.entries.filter { roleFilter == nil || $0.role == roleFilter }
            ForEach(groupedByMonth(filtered), id: \.title) { group in
                Text(group.title.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.tertiaryText)
                    .padding(.top, 4)

                ForEach(group.entries) { entry in
                    entryRow(entry)
                        .onTapGesture { editing = entry }
                        .contextMenu {
                            Button {
                                editing = entry
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                pendingDelete = entry
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
        }
    }

    // MARK: Pieces

    private func statTile(_ title: String, _ value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localizing: title)
                .textCase(.uppercase)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.tertiaryText)
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(localizing: detail)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
    }

    private func topList(_ title: String, _ items: [LogbookStats.Count]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(localizing: title)
                .textCase(.uppercase)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.tertiaryText)
            ForEach(items) { item in
                HStack {
                    Text(item.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    Text("\(item.count)")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
    }

    private func entryRow(_ entry: LogbookEntry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: entry.role.systemImage)
                .font(.subheadline)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(
                    (entry.role == .worked ? AppTheme.positive : AppTheme.accent).gradient,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayFlightNumber)
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                Text([entry.routeText, entry.aircraftType, entry.tailNumber]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                if !entry.notes.isEmpty {
                    Text(entry.notes)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.date.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text(entry.role.title)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .glassCard(padding: 12)
        .contentShape(Rectangle())
    }

    private struct MonthGroup {
        let title: String
        let entries: [LogbookEntry]
    }

    private func groupedByMonth(_ entries: [LogbookEntry]) -> [MonthGroup] {
        let formatter = DateFormatter()
        formatter.dateFormat = "LLLL yyyy"
        var order: [String] = []
        var buckets: [String: [LogbookEntry]] = [:]
        for entry in entries {
            let key = formatter.string(from: entry.date)
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(entry)
        }
        return order.map { MonthGroup(title: $0, entries: buckets[$0] ?? []) }
    }
}
