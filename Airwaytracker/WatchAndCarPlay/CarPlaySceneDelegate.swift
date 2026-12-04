//
//  CarPlaySceneDelegate.swift
//  Airwaytracker
//
//  CarPlay screen: one list with the flights you're tracking, your friends'
//  flights and your favorites. Tap a flight for its status, gate and ETA.
//
//  ⚠️ CarPlay only shows this app after Apple grants a CarPlay entitlement
//  to the Apple Developer account. Until then this code is never used and
//  does nothing. See CARPLAY_AND_WATCH.md in the repo for the steps.
//

import CarPlay
import Combine
import UIKit

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var listTemplate: CPListTemplate?
    private var cancellable: AnyCancellable?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController

        let template = CPListTemplate(title: "Flights", sections: [])
        template.emptyViewTitleVariants = ["No flights yet"]
        template.emptyViewSubtitleVariants = ["Track or star a flight on your iPhone."]
        listTemplate = template
        interfaceController.setRootTemplate(template, animated: false, completion: nil)

        MainActor.assumeIsolated {
            // Make sure the synced data is flowing even if the phone app's
            // window was never opened (CarPlay can launch the app by itself).
            TrackedFlightsStore.shared.start()
            FavoritesStore.shared.start()

            cancellable = FlightGlanceProvider.shared.$snapshot
                .receive(on: RunLoop.main)
                .sink { [weak self] snapshot in
                    self?.update(with: snapshot)
                }
        }
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        cancellable = nil
        listTemplate = nil
        self.interfaceController = nil
    }

    // MARK: Building the list

    private func update(with snapshot: FlightGlanceSnapshot) {
        var sections: [CPListSection] = []
        if !snapshot.tracking.isEmpty {
            sections.append(CPListSection(items: snapshot.tracking.map { item(for: $0) }, header: "Tracking", sectionIndexTitle: nil))
        }
        if !snapshot.friends.isEmpty {
            sections.append(CPListSection(items: snapshot.friends.map { item(for: $0) }, header: "Friends", sectionIndexTitle: nil))
        }
        if !snapshot.favorites.isEmpty {
            sections.append(CPListSection(items: snapshot.favorites.map { item(for: $0) }, header: "Favorites", sectionIndexTitle: nil))
        }
        listTemplate?.updateSections(sections)
    }

    private func item(for glance: FlightGlance) -> CPListItem {
        var detail = "\(glance.route) · \(glance.status)"
        if let owner = glance.ownerName { detail = "\(owner) · " + detail }
        let item = CPListItem(
            text: "\(glance.flightLabel)  \(glance.scheduledTime)",
            detailText: detail,
            image: UIImage(systemName: glance.isArrival ? "airplane.arrival" : "airplane.departure")
        )
        item.handler = { [weak self] _, completion in
            self?.showDetail(for: glance)
            completion()
        }
        return item
    }

    private func showDetail(for glance: FlightGlance) {
        var items: [CPInformationItem] = [
            CPInformationItem(title: "Status", detail: glance.status),
            CPInformationItem(title: glance.isArrival ? "From" : "To", detail: glance.city),
            CPInformationItem(title: "Scheduled", detail: glance.scheduledTime)
        ]
        if let eta = glance.eta {
            items.append(CPInformationItem(title: glance.isArrival ? "ETA" : "ETD", detail: Self.time.string(from: eta)))
        }
        if let gate = glance.gate {
            items.append(CPInformationItem(title: "Gate", detail: gate))
        }
        if let type = glance.aircraftType {
            items.append(CPInformationItem(title: "Aircraft", detail: type))
        }
        if let owner = glance.ownerName {
            items.append(CPInformationItem(title: "Tracked by", detail: owner))
        }

        let template = CPInformationTemplate(
            title: glance.flightLabel,
            layout: .twoColumn,
            items: items,
            actions: []
        )
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm a"
        return f
    }()
}
