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

            Color.black.opacity(0.15).ignoresSafeArea()

            VStack {
                Spacer()

                VStack(spacing: 6) {
                    Text("uWired")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundColor(.white)
                    Text("Create Account")
                        .font(.system(.title3, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                }
                .padding(.bottom, 20)

                VStack(spacing: 16) {
                    TextField("Email or Username", text: $email)
                        .padding()
                        .background(Color.white.opacity(0.9))
                        .cornerRadius(12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.4)))
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)

                    ZStack {
                        if isPasswordVisible {
                            TextField("Password", text: $password)
                                .padding()
                        } else {
                            SecureField("Password", text: $password)
                                .padding()
                        }
                        HStack {
                            Spacer()
                            Button {
                                isPasswordVisible.toggle()
                            } label: {
                                Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                    .foregroundColor(.gray)
                            }
                            .padding(.trailing, 16)
                            .accessibilityLabel(isPasswordVisible ? "Hide password" : "Show password")
                        }
                    }
                    .background(Color.white.opacity(0.9))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.4)))

                    ZStack {
                        if isConfirmPasswordVisible {
                            TextField("Confirm Password", text: $confirmPassword)
                                .padding()
                        } else {
                            SecureField("Confirm Password", text: $confirmPassword)
                                .padding()
                        }
                        HStack {
                            Spacer()
                            Button {
                                isConfirmPasswordVisible.toggle()
                            } label: {
                                Image(systemName: isConfirmPasswordVisible ? "eye.slash" : "eye")
                                    .foregroundColor(.gray)
                            }
                            .padding(.trailing, 16)
                            .accessibilityLabel(isConfirmPasswordVisible ? "Hide password" : "Show password")
                        }
                    }
                    .background(Color.white.opacity(0.9))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.4)))

                    Button {
                        Task {
                            await signUp()
                        }
                    } label: {
                        Text("Sign Up")
                            .foregroundColor(.white)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.blue)
                            .cornerRadius(12)
                    }

                    if let errorMessage = errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                    }

                    VStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Text("Already have an account?")
                                .font(.subheadline)
                                .foregroundColor(.black)

                            Text("Log In")
                                .font(.subheadline)
                                .foregroundColor(.blue)
                                .onTapGesture {
                                    presentationMode.wrappedValue.dismiss()
                                }
                        }
                    }
                    .padding(.top, 20)
                }
                .padding()
                .background(Color.white.opacity(0.85))
                // The form sits on a white card, so always draw it in light colors.
                // In Dark Mode typed text, placeholders and "Remember Me" were white on white.
                .environment(\.colorScheme, .light)
                .cornerRadius(20)
                .shadow(radius: 10)
                .padding(.horizontal)
                .padding(.top, 20)

                Spacer()
            }

            if showToast {
                VStack {
                    Spacer()
                    Text(localizing: toastMessage)
                        .font(.footnote)
                        .padding()
                        // Was white text on a white background, unreadable in any mode.
                        .background(Color.black.opacity(0.85))
                        .foregroundColor(.white)
                        .cornerRadius(12)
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

