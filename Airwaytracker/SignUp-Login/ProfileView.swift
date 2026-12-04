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

                        menuItem(icon: "rectangle.grid.2x2.fill", label: "Dashboard", isSelected: true)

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

                        NavigationLink(
                            destination: ProfileSettingsView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "gearshape.fill", label: "Settings")
                        }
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
                    Text("version 1.3")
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

            Text(label)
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

            if label != "Dashboard" {
                Image(systemName: "chevron.right")
                    .foregroundColor(.gray)
            }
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
import FirebaseAuth
import SwiftUI

struct ProfileSettingsView: View {

    @AppStorage("darkMode") private var darkMode = false
    @AppStorage("useAviationWeather") private var useAviationWeather = false

    @State private var notificationsEnabled = true
    @State private var selectedLanguage = "English"

    @State private var showLogoutConfirmation = false
    @State private var confirmDeletePrompt = false
    @State private var showPasswordPrompt = false
    @State private var password = ""
    @State private var deletionStatus: String?

    let languages = ["English", "Spanish", "French", "German"]

    var body: some View {
        Form {

            Section(header: Text("Preferences")) {

                Toggle("Dark Mode", isOn: $darkMode)

                Toggle("Email Notifications", isOn: $notificationsEnabled)

                Picker("Language", selection: $selectedLanguage) {
                    ForEach(languages, id: \.self) { lang in
                        Text(lang)
                    }
                }

                Toggle("Show aviation-style weather (METAR)", isOn: $useAviationWeather)
            }

            Section(header: Text("Account")) {

                Button("Reset Password") {
                    if let email = Auth.auth().currentUser?.email {
                        Auth.auth().sendPasswordReset(withEmail: email) { error in
                            if let error = error {
                                deletionStatus = "Error: \(error.localizedDescription)"
                            } else {
                                deletionStatus = "Password reset email sent to \(email)"
                            }
                        }
                    }
                }

                Button("Delete Account", role: .destructive) {
                    confirmDeletePrompt = true
                }

                if let status = deletionStatus {
                    Text(status)
                        .font(.footnote)
                        .foregroundColor(.gray)
                }
            }
            // Upgrade / restore rows. Shows nothing while the paid tier is off.
            PaidTierSettingsSection()
            Section(header: Text("Developer")) {
                  NavigationLink("Live Activity Debug") {
                      LiveActivityDiagnosticsView()
                  }
              }
            Section {
                Button("Log Out", role: .destructive) {
                    showLogoutConfirmation = true
                }
            }
        }
        .navigationTitle("Settings")

        .confirmationDialog(
            "Are you sure you want to log out?",
            isPresented: $showLogoutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Log Out", role: .destructive) {
                try? Auth.auth().signOut()
            }
            Button("Cancel", role: .cancel) { }
        }

        .confirmationDialog(
            "Are you sure you want to delete your account?",
            isPresented: $confirmDeletePrompt,
            titleVisibility: .visible
        ) {
            Button("Yes, Delete Account", role: .destructive) {
                showPasswordPrompt = true
            }
            Button("Cancel", role: .cancel) { }
        }

        .sheet(isPresented: $showPasswordPrompt) {
            VStack(spacing: 16) {
                Text("Enter your password to delete account")
                    .font(.headline)

                SecureField("Password", text: $password)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .padding(.horizontal)

                HStack(spacing: 20) {
                    Button("Cancel") {
                        showPasswordPrompt = false
                        password = ""
                    }

                    Button("Delete Account", role: .destructive) {
                        tryDeleteAccount()
                        showPasswordPrompt = false
                    }
                }

                if let status = deletionStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundColor(.gray)
                }
            }
            .padding()
        }
    }

    private func tryDeleteAccount() {
        guard let user = Auth.auth().currentUser,
              let credentialEmail = user.email else { return }

        let credential = EmailAuthProvider.credential(
            withEmail: credentialEmail,
            password: password
        )

        user.reauthenticate(with: credential) { _, error in
            if let error = error {
                deletionStatus = "Error: \(error.localizedDescription)"
                return
            }

            user.delete { error in
                if let error = error {
                    deletionStatus = "Error: \(error.localizedDescription)"
                } else {
                    deletionStatus = "Account deleted"
                }
            }
        }
    }
}
