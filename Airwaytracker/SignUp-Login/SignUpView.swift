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
    
    @Environment(\.presentationMode) var presentationMode

    @State private var email: String = ""
    @State private var password: String = ""
    @State private var confirmPassword: String = ""
    @State private var errorMessage: String?
    @State private var isPasswordVisible = false
    @State private var isConfirmPasswordVisible = false
    @State private var showToast = false
    @State private var toastMessage = ""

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
                        Text("uWired")
                            .font(AppTheme.Typography.display)
                            .foregroundColor(.white)
                        Text("Create Account")
                            .font(.system(.title3, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    .padding(.bottom, 24)

                    VStack(spacing: 14) {
                        AuthField(systemImage: "envelope.fill") {
                            TextField("Email or Username", text: $email)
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
                            Text("Sign Up")
                        }
                        .buttonStyle(.appPrimary)

                        if let errorMessage = errorMessage {
                            Label {
                                Text(errorMessage)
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

            if showToast {
                VStack {
                    Spacer()
                    Text(localizing: toastMessage)
                        .font(.footnote)
                        .padding()
                        // Was white text on a white background, unreadable in any mode.
                        .background(.black.opacity(0.85), in: Capsule())
                        .foregroundColor(.white)
                        .padding(.bottom, 30)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                withAnimation {
                                    showToast = false
                                }
                            }
                        }
                }
                .animation(.easeInOut, value: showToast)
            }
        }
    }

    func signUp() async {
        guard password == confirmPassword else {
            errorMessage = "Passwords do not match."
            return
        }

        guard !email.isEmpty, !password.isEmpty else {
            errorMessage = "Please fill in all fields."
            return
        }

        do {
            let result = try await Auth.auth().createUser(withEmail: email, password: password)
            let user = result.user
            try await user.sendEmailVerification()
            toastMessage = "Verification email sent! Please check your inbox."
            withAnimation { showToast = true }
            // Optional: Log out user after sign-up and require email verification before logging in
            try Auth.auth().signOut()
            presentationMode.wrappedValue.dismiss()
        } catch {
            errorMessage = "Sign Up failed: \(error.localizedDescription)"
        }
    }
}

// MARK: - Preview

