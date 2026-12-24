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
    /// The email from the last sign-in, kept only while "Remember Me" is on.
    @AppStorage("rememberedEmail") private var rememberedEmail = ""
    @State private var email: String = ""
    @State private var password: String = ""
    @State private var errorMessage: String?
    @State private var showingVerificationAlert = false
    @State private var isPasswordVisible = false
    @AppStorage("rememberEmail") private var rememberMe = false
    @State private var isSigningIn = false
    /// Good news that should stay on screen, unlike a toast.
    @State private var notice: String?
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

            // Darker toward the bottom so the form always reads well over the video.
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
                        Image(systemName: "airplane.departure")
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
                        Text("Welcome back")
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
                                .textContentType(.password)

                                Button {
                                    isPasswordVisible.toggle()
                                } label: {
                                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .accessibilityLabel(isPasswordVisible ? "Hide password" : "Show password")
                            }
                        }

                        HStack {
                            Button {
                                rememberMe.toggle()
                                if !rememberMe { rememberedEmail = "" }
                                Haptics.selection()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: rememberMe ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(rememberMe ? AppTheme.accent : .white.opacity(0.6))
                                    Text("Remember Me")
                                        .font(.subheadline)
                                        .foregroundColor(.white.opacity(0.9))
                                }
                            }
                            .accessibilityAddTraits(rememberMe ? .isSelected : [])

                            Spacer()

                            Button {
                                if SignInMessages.cleaned(email).isEmpty {
                                    toastMessage = "Enter your email above to reset your password."
                                    withAnimation { showToast = true }
                                } else {
                                    Auth.auth().sendPasswordReset(withEmail: SignInMessages.cleaned(email)) { error in
                                        if let error = error {
                                            toastMessage = SignInMessages.text(for: error)
                                        } else {
                                            toastMessage = "Password reset email sent. Check your inbox."
                                        }
                                        withAnimation { showToast = true }
                                    }
                                }
                            } label: {
                                Text("Forgot Password?")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                        .padding(.horizontal, 4)

                    Button {
                        Task { await signIn() }
                    } label: {
                        if isSigningIn {
                            ProgressView().tint(.white)
                        } else {
                            Text("Log In")
                        }
                    }
                    .buttonStyle(.appPrimary)
                    .disabled(SignInMessages.cleaned(email).isEmpty || password.isEmpty || isSigningIn)

                    if let notice {
                        InlineNotice(text: notice, systemImage: "envelope.badge.fill", color: AppTheme.positive)
                    }

                    if let errorMessage = errorMessage {
                        Label {
                            Text(localizing: errorMessage)
                        } icon: {
                            Image(systemName: "exclamationmark.circle.fill")
                        }
                        .font(.footnote)
                        .foregroundStyle(AppTheme.danger)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                    }

                    HStack(spacing: 10) {
                        Rectangle().frame(height: 1).foregroundColor(.white.opacity(0.2))
                        Text("OR")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.white.opacity(0.6))
                        Rectangle().frame(height: 1).foregroundColor(.white.opacity(0.2))
                    }
                    .padding(.top, 4)

                    HStack(spacing: 16) {
                        Button {
                            toastMessage = "This feature is coming soon. Stay tuned!"
                            withAnimation { showToast = true }
                        } label: {
                            Image("googleicon1")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 24, height: 24)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
                        }
                        .accessibilityLabel("Sign in with Google")

                        Button {
                            toastMessage = "This feature is coming soon. Stay tuned!"
                            withAnimation { showToast = true }
                        } label: {
                            Image("x-50")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 22, height: 22)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
                        }
                        .accessibilityLabel("Sign in with X")
                    }

                    HStack(spacing: 4) {
                        Text("New here?")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.75))
                        Button("Create an account") {
                            showSignUp = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                    }
                    .padding(.top, 4)
                }
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: AppTheme.Radius.hero, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.Radius.hero, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )
                // The form is frosted glass over the video, so always draw it in
                // dark colors: white text on dark glass reads well in either mode.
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
        .alert("Email Not Verified", isPresented: $showingVerificationAlert) {
            Button("Send Again") { Task { await resendVerification() } }
            Button("OK", role: .cancel) { }
        } message: {
            Text("Please verify your email before logging in. Check your inbox.")
        }
        .fullScreenCover(isPresented: $showSignUp) {
            SignUpView(isLoggedIn: $isLoggedIn, showLogin: $showSignUp) { newEmail, message in
                email = newEmail
                password = ""
                errorMessage = nil
                notice = message
            }
        }
        .onAppear {
            if rememberMe && email.isEmpty { email = rememberedEmail }
        }
    }

    private func signIn() async {
        isSigningIn = true
        defer { isSigningIn = false }
        errorMessage = nil
        notice = nil
        let address = SignInMessages.cleaned(email)
        do {
            let user = try await Auth.auth().signIn(withEmail: address, password: password).user
            // Force a user reload to ensure latest verification state
            try await user.reload()

            if user.isEmailVerified {
                rememberedEmail = rememberMe ? address : ""
                isLoggedIn = true
            } else {
                try Auth.auth().signOut()
                showingVerificationAlert = true
            }
        } catch {
            errorMessage = SignInMessages.text(for: error)
        }
    }

    /// The first email can land in spam or expire, and without a new one the
    /// account could never be used. Firebase only sends it to a signed-in
    /// user, so sign in for a moment.
    private func resendVerification() async {
        do {
            let user = try await Auth.auth().signIn(withEmail: SignInMessages.cleaned(email), password: password).user
            defer { try? Auth.auth().signOut() }
            try await user.sendEmailVerification()
            notice = "Verification email sent. Check your inbox and your spam folder."
        } catch {
            errorMessage = SignInMessages.text(for: error)
        }
    }
}

/// Text field on the frosted sign-in cards: icon on the left, soft fill, rounded.
struct AuthField<Field: View>: View {
    let systemImage: String
    @ViewBuilder var field: () -> Field

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 20)
                .accessibilityHidden(true)
            field()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                .stroke(Color.white.opacity(0.15), lineWidth: 1)
        )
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
