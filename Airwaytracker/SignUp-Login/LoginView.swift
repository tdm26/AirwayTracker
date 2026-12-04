//
//  LoginView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/8/25.
//
import SwiftUI
import AVKit
import FirebaseAuth

struct LoginView: View {
    @Binding var isLoggedIn: Bool
    @State private var email: String = ""
    @State private var password: String = ""
    @State private var errorMessage: String?
    @State private var showingVerificationAlert = false
    @State private var isPasswordVisible = false
    @State private var rememberMe = false
    @State private var showToast = false
    @State private var toastMessage = ""
    @State private var showSignUp = false

    @StateObject private var videoPlayerLooper = VideoPlayerLooper(videoName: "airplane-uhd_3840_2160_25fps", videoExtension: "mp4")

    var body: some View {
        ZStack {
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
                    Text("Welcome")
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
                            TextField("Password", text: $password).padding()
                        } else {
                            SecureField("Password", text: $password).padding()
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

                    HStack {
                        Button {
                            rememberMe.toggle()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: rememberMe ? "checkmark.square.fill" : "square")
                                    .foregroundColor(rememberMe ? .blue : .gray)
                                Text("Remember Me")
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                            }
                        }
                        .accessibilityAddTraits(rememberMe ? .isSelected : [])

                        Spacer()

                        Button {
                            if email.isEmpty {
                                toastMessage = "Enter your email above to reset your password."
                                withAnimation { showToast = true }
                            } else {
                                Auth.auth().sendPasswordReset(withEmail: email) { error in
                                    if let error = error {
                                        toastMessage = "Error: \(error.localizedDescription)"
                                    } else {
                                        toastMessage = "Password reset email sent. Check your inbox."
                                    }
                                    withAnimation { showToast = true }
                                }
                            }
                        } label: {
                            Text("Forgot Password?")
                                .font(.subheadline)
                                .foregroundColor(.blue)
                        }
                    }
                    .padding(.horizontal)

                    Button {
                        Task {
                            do {
                                let result = try await Auth.auth().signIn(withEmail: email, password: password)
                                let user = result.user
                                print("✅ Login success for user: \(user.email ?? "")")

                                // Force a user reload to ensure latest verification state
                                try await user.reload()

                                if user.isEmailVerified {
                                    DispatchQueue.main.async {
                                        isLoggedIn = true
                                    }
                                } else {
                                    try Auth.auth().signOut()
                                    showingVerificationAlert = true
                                }
                            } catch {
                                errorMessage = "Login failed: \(error.localizedDescription)"
                            }
                        }
                    } label: {
                        Text("Log In")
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
                            Text("New User?")
                                .font(.subheadline)
                                .foregroundColor(.black)

                            Text("Sign Up")
                                .font(.subheadline)
                                .foregroundColor(.blue)
                                .onTapGesture {
                                    showSignUp = true
                                }
                        }

                        HStack {
                            Rectangle().frame(width: 80, height: 1).foregroundColor(.black.opacity(0.6))
                            Text("OR")
                                .font(.footnote)
                                .foregroundColor(.black.opacity(0.6))
                                .padding(.horizontal, 8)
                            Rectangle().frame(width: 80, height: 1).foregroundColor(.black.opacity(0.6))
                        }
                    }

                    HStack(spacing: 40) {
                        Button {
                            toastMessage = "This feature is coming soon. Stay tuned!"
                            withAnimation { showToast = true }
                        } label: {
                            Image("googleicon1")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 30, height: 30)
                        }
                        .accessibilityLabel("Sign in with Google")

                        Button {
                            toastMessage = "This feature is coming soon. Stay tuned!"
                            withAnimation { showToast = true }
                        } label: {
                            Image("x-50")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 30, height: 30)
                        }
                        .accessibilityLabel("Sign in with X")
                    }
                    .padding(.top, 8)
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
        .alert("Email Not Verified", isPresented: $showingVerificationAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Please verify your email before logging in. Check your inbox.")
        }
        .fullScreenCover(isPresented: $showSignUp) {
            SignUpView(isLoggedIn: $isLoggedIn, showLogin: $showSignUp)
        }
    }
}

// MARK: - Video Player Looper
class VideoPlayerLooper: ObservableObject {
    let player: AVPlayer

    init(videoName: String, videoExtension: String) {
        guard let url = Bundle.main.url(forResource: videoName, withExtension: videoExtension) else {
            fatalError("Video file \(videoName).\(videoExtension) not found in bundle!")
        }

        let playerItem = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: playerItem)
        player.isMuted = true
        player.actionAtItemEnd = .none

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(loopVideo),
            name: .AVPlayerItemDidPlayToEndTime,
            object: playerItem
        )
    }

    @objc private func loopVideo() {
        player.seek(to: .zero)
        player.play()
        player.rate = 0.5
    }
}

// MARK: - Preview
#Preview {
    LoginView(isLoggedIn: .constant(false))
}
