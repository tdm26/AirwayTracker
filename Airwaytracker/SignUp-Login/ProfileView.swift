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
    @State private var displayName: String = ""
    @State private var isNavigatingDeeper = false
    @State private var isEditingName = false
    @State private var newName = ""
    @State private var nameError: String?

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {

                    // Header
                    HStack(spacing: 16) {
                        Text(initials)
                            .font(.system(.title2, design: .rounded, weight: .bold))
                            .foregroundStyle(AppTheme.onAccent)
                            .frame(width: 60, height: 60)
                            .background(AppTheme.accent.gradient, in: Circle())
                            .shadow(color: AppTheme.accent.opacity(0.35), radius: 8, x: 0, y: 4)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Signed in as")
                                .font(AppTheme.Typography.eyebrow)
                                .foregroundStyle(AppTheme.secondaryText)

                            Text(displayName)
                                .font(AppTheme.Typography.title)
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }

                        Spacer()

                        Button {
                            newName = Auth.auth().currentUser?.displayName ?? ""
                            isEditingName = true
                        } label: {
                            Image(systemName: "pencil")
                                .font(.headline)
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit name")
                    }
                    .glassCard()

                    if let nameError {
                        InlineNotice(text: nameError)
                    }

                    // Menu items
                    VStack(spacing: 0) {
                        NavigationLink(
                            destination: AppSettingsView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "gearshape.fill", label: "Settings", tint: Color(red: 0.45, green: 0.50, blue: 0.60))
                        }

                        Divider().overlay(AppTheme.divider).padding(.leading, 56)

                        NavigationLink(
                            destination: PrivacyPolicyView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "hand.raised.fill", label: "Privacy Policy", tint: AppTheme.accent)
                        }

                        #if DEBUG
                        // Placeholder screens. Hidden from App Store builds because
                        // Apple rejects apps with unfinished "coming soon" pages.
                        Divider().overlay(AppTheme.divider).padding(.leading, 56)

                        NavigationLink(
                            destination: ActivitiesView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "waveform.path.ecg", label: "Activities", tint: AppTheme.positive)
                        }

                        Divider().overlay(AppTheme.divider).padding(.leading, 56)

                        NavigationLink(
                            destination: PaymentsPlaceholderView()
                                .onAppear { isNavigatingDeeper = true }
                                .onDisappear { isNavigatingDeeper = false }
                        ) {
                            menuItem(icon: "creditcard.fill", label: "Payments", tint: AppTheme.warning)
                        }
                        #endif
                    }
                    .glassCard(padding: 4)

                    // Logout
                    Button {
                        do {
                            try Auth.auth().signOut()
                            Haptics.tap()
                            isLoggedIn = false
                        } catch {
                            Haptics.error()
                            print("Sign out failed:", error.localizedDescription)
                        }
                    } label: {
                        Label("Log Out", systemImage: "rectangle.portrait.and.arrow.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle(color: AppTheme.danger))

                    // Version
                    Text("Version \(AppSettingsView.versionText)")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.tertiaryText)
                        .frame(maxWidth: .infinity)
                }
                .padding(AppTheme.screenPadding)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let user = Auth.auth().currentUser {
                if let name = user.displayName, !name.isEmpty {
                    displayName = name
                } else if let email = user.email {
                    displayName = String(email.split(separator: "@").first ?? "")
                } else {
                    displayName = "Traveler"
                }
            }
        }
        .navigationBarBackButtonHidden(isNavigatingDeeper)
        .alert("Your name", isPresented: $isEditingName) {
            TextField("Name", text: $newName)
                .textContentType(.givenName)
            Button("Save") { Task { await saveName() } }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The app greets you with this name, and people you share flights with see it.")
        }
    }

    private func saveName() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let user = Auth.auth().currentUser else { return }
        let request = user.createProfileChangeRequest()
        request.displayName = name
        do {
            try await request.commitChanges()
            displayName = name
            nameError = nil
        } catch {
            nameError = SignInMessages.text(for: error)
        }
    }

    /// "JD" for "Jane Doe", "J" for "jane".
    private var initials: String {
        let parts = displayName.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" })
        let letters = parts.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "✈︎" : letters.joined()
    }

    // MARK: Menu item
    @ViewBuilder
    func menuItem(icon: String, label: String, tint: Color = AppTheme.accent, badge: Int? = nil) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.onAccent)
                .frame(width: 30, height: 30)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Text(localizing: label)
                .foregroundStyle(AppTheme.primaryText)

            Spacer()

            if let badge = badge, badge > 0 {
                Text("\(badge)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.onAccent)
                    .padding(6)
                    .background(Circle().fill(AppTheme.danger))
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}


// MARK: Activities
struct ActivitiesView: View {
    var body: some View {
        EmptyStateView(
            systemImage: "waveform.path.ecg",
            title: "No activity yet",
            message: "Your recent tracking and alerts will show up here."
        )
        .background(AppBackground())
        .navigationTitle("Activities")
    }
}


// MARK: Payments placeholder (Stripe removed)
struct PaymentsPlaceholderView: View {
    var body: some View {
        EmptyStateView(
            systemImage: "creditcard",
            title: "Payments Coming Soon",
            message: "Stripe has been removed. You can add another provider later."
        )
        .background(AppBackground())
        .navigationTitle("Payments")
    }
}
