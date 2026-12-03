//
//  PushAlertsSetup.swift
//  Airwaytracker
//
//  Hooks the app up for flight alerts:
//  - shows alerts as banners even while the app is open,
//  - registers for push and saves this phone's push token on the signed-in
//    account (users/{uid}.fcmTokens), so the server in /functions can send
//    takeoff / landing / delay alerts when the app is closed.
//
//  Without the server deployed, the token is simply unused and the app's own
//  alerts still work.
//

import UIKit
import UserNotifications
import FirebaseAuth
import FirebaseFirestore
import FirebaseMessaging

final class PushAlertsSetup: NSObject, UNUserNotificationCenterDelegate, MessagingDelegate {

    static let shared = PushAlertsSetup()

    private var authListener: AuthStateDidChangeListenerHandle?
    private var latestToken: String?

    /// Call once from application(_:didFinishLaunchingWithOptions:), after FirebaseApp.configure().
    func configure(_ application: UIApplication) {
        UNUserNotificationCenter.current().delegate = self
        Messaging.messaging().delegate = self
        application.registerForRemoteNotifications()

        // Save the token again whenever someone signs in.
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard user != nil, let token = self?.latestToken else { return }
            self?.saveToken(token)
        }
    }

    // MARK: MessagingDelegate

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        latestToken = fcmToken
        saveToken(fcmToken)
    }

    private func saveToken(_ token: String) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Firestore.firestore().collection("users").document(uid).setData(
            ["fcmTokens": FieldValue.arrayUnion([token])],
            merge: true
        )
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Show alerts as a banner even when the app is open.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        remember(notification)
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        remember(response.notification)
        completionHandler()
    }

    private func remember(_ notification: UNNotification) {
        let userInfo = notification.request.content.userInfo
        Task { @MainActor in
            FlightAlertNotifier.recordRemoteAlert(userInfo: userInfo)
        }
    }
}
