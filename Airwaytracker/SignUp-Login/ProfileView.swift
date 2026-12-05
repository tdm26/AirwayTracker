//
//  ProfileView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/24/25.
//
import SwiftUI
import Foundation
import Combine
import FirebaseAuth
import MapKit


struct ProfileView: View {
    @Binding var isLoggedIn: Bool
    @Environment(\.colorScheme) var colorScheme
    @State private var displayName: String = ""
    @State private var isNavigatingDeeper = false

    var body: some View {
        ZStack {
            (colorScheme == .dark ? Color.black : Color.white).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {

                // Header
                HStack(spacing: 16) {
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .frame(width: 50, height: 50)
                        .foregroundColor(.blue)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Profile Menu")
                            .font(.subheadline)
                            .foregroundColor(.gray)

                        Text(displayName)
                            .font(.headline)
                            .foregroundColor(colorScheme == .dark ? .white : .black)
                    }

                    Spacer()
                }
                .padding()

                // Menu items
                ScrollView {
                    VStack(spacing: 0) {

                        NavigationLink(
                            destination: AppSettingsView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "gearshape.fill", label: "Settings")
                        }

                        NavigationLink(
                            destination: PrivacyPolicyView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "hand.raised.fill", label: "Privacy Policy")
                        }

                        #if DEBUG
                        // Placeholder screens. Hidden from App Store builds because
                        // Apple rejects apps with unfinished "coming soon" pages.
                        NavigationLink(
                            destination: ActivitiesView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "waveform.path.ecg", label: "Activities")
                        }

                        NavigationLink(
                            destination: PaymentsPlaceholderView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "creditcard.fill", label: "Payments")
                        }
                        #endif
                    }
                    .padding(.horizontal)
                }

                Spacer()

                // Logout
                HStack {
                    Spacer()
                    Button {
                        do {
                            try Auth.auth().signOut()
                            isLoggedIn = false
                        } catch {
                            print("Sign out failed:", error.localizedDescription)
                        }
                    } label: {
                        HStack {
                            Image(systemName: "arrow.backward.circle")
                            Text("Logout").fontWeight(.semibold)
                        }
                        .foregroundColor(.red)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 24)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(12)
                    }
                    Spacer()
                }
                .padding(.bottom, 8)

                // Version
                HStack {
                    Spacer()
                    Text("Version \(AppSettingsView.versionText)")
                        .font(.footnote)
                        .foregroundColor(.gray)
                        .padding(.bottom, 8)
                    Spacer()
                }
            }
        }
        .onAppear {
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
        .navigationBarBackButtonHidden(isNavigatingDeeper)
    }

    // MARK: Menu item
    @ViewBuilder
    func menuItem(icon: String, label: String, badge: Int? = nil, isSelected: Bool = false) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(isSelected ? .blue : .primary)

            Text(localizing: label)
                .foregroundColor(isSelected ? .blue : .primary)
                .fontWeight(isSelected ? .semibold : .regular)

            Spacer()

            if let badge = badge, badge > 0 {
                Text("\(badge)")
                    .font(.caption)
                    .foregroundColor(.white)
                    .padding(6)
                    .background(Circle().fill(Color.red))
            }

            Image(systemName: "chevron.right")
                .foregroundColor(.gray)
        }
        .padding()
        .background(isSelected ? Color.blue.opacity(0.1) : Color.clear)
        .cornerRadius(12)
    }
}


// MARK: Activities
struct ActivitiesView: View {
    var body: some View {
        VStack {
            Text("Activities Info")
                .font(.largeTitle)
                .padding()
            Spacer()
        }
        .navigationTitle("Activities")
        .background(Color(.systemGroupedBackground))
    }
}


// MARK: Payments placeholder (Stripe removed)
struct PaymentsPlaceholderView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("Payments Coming Soon")
                .font(.title2)
                .padding(.top)

            Text("Stripe has been removed. You can add another provider later.")
                .font(.subheadline)
                .foregroundColor(.gray)
                .multilineTextAlignment(.center)
                .padding()

            Spacer()
        }
        .navigationTitle("Payments")
        .background(Color(.systemGroupedBackground))
    }
}
