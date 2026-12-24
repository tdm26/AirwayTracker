//
//  SignInMessages.swift
//  Airwaytracker
//
//  Plain words for the sign-in problems people actually hit. Firebase's own
//  text for a mistyped password is "The supplied auth credential is malformed
//  or has expired."
//

import Foundation

enum SignInMessages {
    /// Codes from FirebaseAuth's AuthErrorCode.
    static func text(for error: Error) -> String {
        let error = error as NSError
        guard error.domain == "FIRAuthErrorDomain" else { return error.localizedDescription }
        switch error.code {
        case 17004, 17009, 17011: return "That email and password don't match an account."
        case 17005: return "This account has been turned off."
        case 17007: return "There is already an account with that email. Log in instead."
        case 17008: return "That doesn't look like an email address."
        case 17010: return "Too many tries. Wait a few minutes and try again."
        case 17020: return "No connection. Check your signal and try again."
        case 17026: return "Pick a longer password, at least 6 characters."
        default: return error.localizedDescription
        }
    }

    /// Autofill and the keyboard's suggestions often leave a space at the end,
    /// which Firebase rejects.
    static func cleaned(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
