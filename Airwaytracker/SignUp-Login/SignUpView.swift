//
//  SignUpView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/8/25.
//

import SwiftUI
import AVKit
import FirebaseAuth

struct SignUpView: View {
    @Binding var isLoggedIn: Bool
    @Binding var showLogin: Bool
    /// Called with the email and what to tell the person, so the login screen
    /// can show it. This screen closes too fast for a message of its own.
    var onAccountCreated: (_ email: String, _ message: String) -> Void = { _, _ in }
    
    @Environment(\.presentationMode) var presentationMode

    @State private var email: String = ""
    @State private var password: String = ""
    @State private var confirmPassword: String = ""
    @State private var errorMessage: String?
    @State private var isPasswordVisible = false
    @State private var isConfirmPasswordVisible = false
    @State private var isSigningUp = false

    @StateObject private var videoPlayerLooper = VideoPlayerLooper(videoName: "airplane-uhd_3840_2160_25fps", videoExtension: "mp4")

    var body: some View {
        ZStack {
            // Background video
            VideoPlayer(player: videoPlayerLooper.player)
                .ignoresSafeArea()
                .onAppear {
                    videoPlayerLooper.player.play()
                    videoPlayerLooper.player.rate = 0.5
                }

            LinearGradient(
                colors: [Color.black.opacity(0.10), Color.black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer(minLength: 40)

                    VStack(spacing: 6) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(AppTheme.accent.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: AppTheme.accent.opacity(0.5), radius: 16, x: 0, y: 8)
                            .padding(.bottom, 10)
                            .accessibilityHidden(true)
                        Text(verbatim: "Airwaytracker")
                            .font(AppTheme.Typography.display)
                            .foregroundColor(.white)
                        Text("Create Account")
                            .font(.system(.title3, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    .padding(.bottom, 24)

                    VStack(spacing: 14) {
                        AuthField(systemImage: "envelope.fill") {
                            TextField("Email", text: $email)
                                .keyboardType(.emailAddress)
                                .textContentType(.username)
                                .autocapitalization(.none)
                                .autocorrectionDisabled()
                        }

                        AuthField(systemImage: "lock.fill") {
                            HStack {
                                Group {
                                    if isPasswordVisible {
                                        TextField("Password", text: $password)
                                    } else {
                                        SecureField("Password", text: $password)
                                    }
                                }
                                .textContentType(.newPassword)

                                Button {
                                    isPasswordVisible.toggle()
                                } label: {
                                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .accessibilityLabel(isPasswordVisible ? "Hide password" : "Show password")
                            }
                        }

                        AuthField(systemImage: "lock.rotation") {
                            HStack {
                                Group {
                                    if isConfirmPasswordVisible {
                                        TextField("Confirm Password", text: $confirmPassword)
                                    } else {
                                        SecureField("Confirm Password", text: $confirmPassword)
                                    }
                                }
                                .textContentType(.newPassword)

                                Button {
                                    isConfirmPasswordVisible.toggle()
                                } label: {
                                    Image(systemName: isConfirmPasswordVisible ? "eye.slash" : "eye")
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .accessibilityLabel(isConfirmPasswordVisible ? "Hide password" : "Show password")
                            }
                        }

                        Button {
                            Task {
                                await signUp()
                            }
                        } label: {
                            if isSigningUp {
                                ProgressView().tint(.white)
                            } else {
                                Text("Sign Up")
                            }
                        }
                        .buttonStyle(.appPrimary)
                        .disabled(isSigningUp)

                        if let errorMessage = errorMessage {
                            Label {
                                Text(localizing: errorMessage)
                            } icon: {
                                Image(systemName: "exclamationmark.circle.fill")
                            }
                            .font(.footnote)
                            .foregroundStyle(AppTheme.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity)
                        }

                        HStack(spacing: 4) {
                            Text("Already have an account?")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.75))
                            Button("Log In") {
                                presentationMode.wrappedValue.dismiss()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                        }
                        .padding(.top, 8)
                    }
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: AppTheme.Radius.hero, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.Radius.hero, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )
                    // Frosted glass over the video: always dark, so white text reads well.
                    .environment(\.colorScheme, .dark)
                    .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)
                    .frame(maxWidth: 440)
                    .padding(.horizontal)
                    .animation(AppTheme.Motion.spring, value: errorMessage)

                    Spacer(minLength: 40)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    func signUp() async {
        guard password == confirmPassword else {
            errorMessage = "Passwords do not match."
            return
        }

        let address = SignInMessages.cleaned(email)
        guard !address.isEmpty, !password.isEmpty else {
            errorMessage = "Please fill in all fields."
            return
        }

        isSigningUp = true
        defer { isSigningUp = false }
        errorMessage = nil
        do {
            let user = try await Auth.auth().createUser(withEmail: address, password: password).user
            // The account exists from here on, so a failed email must not look
            // like a failed sign-up: logging in offers to send it again.
            var message = "Account created. Open the link in the email we sent you, then log in."
            do {
                try await user.sendEmailVerification()
            } catch {
                message = "Account created, but the verification email didn't send. Log in to send it again."
            }
            try? Auth.auth().signOut()
            onAccountCreated(address, message)
            presentationMode.wrappedValue.dismiss()
        } catch {
            errorMessage = SignInMessages.text(for: error)
        }
    }
}

// MARK: - Preview

