//
//  RootView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/19/25.
//
import SwiftUI
import FirebaseAuth

struct RootView: View {
    @State private var isLoggedIn = false
    @State private var authListenerHandle: AuthStateDidChangeListenerHandle?

    var body: some View {
        Group {
            if isLoggedIn {
                HomeView(isLoggedIn: $isLoggedIn)
            } else {
                LoginView(isLoggedIn: $isLoggedIn)
            }
        }
        .onAppear {
            // onAppear can fire more than once; don't stack auth listeners.
            guard authListenerHandle == nil else { return }
            authListenerHandle = Auth.auth().addStateDidChangeListener { _, user in
                guard let user = user else {
                    isLoggedIn = false
                    return
                }

                // Reload to ensure email verification status is current
                user.reload { error in
                    if let error = error {
                        print("❌ Failed to reload user: \(error.localizedDescription)")
                        isLoggedIn = false
                    } else {
                        isLoggedIn = user.isEmailVerified
                        print("✅ Auth listener triggered. Email verified: \(user.isEmailVerified)")
                    }
                }
            }
        }
        .onDisappear {
            if let handle = authListenerHandle {
                Auth.auth().removeStateDidChangeListener(handle)
                authListenerHandle = nil
            }
        }
    }
}
