//
//  BorderView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/10/25.
//
import SwiftUI
struct BorderedSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
                .font(.headline)
                .foregroundColor(.black)
            Spacer()
            ZStack {
                // Outer track with gray stroke
                RoundedRectangle(cornerRadius: 16)
                    .stroke(AppTheme.cardStroke, lineWidth: 1.5)
                    .frame(width: 51, height: 31)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(configuration.isOn ? AppTheme.accent : Color.white)
                    )

                // Thumb (circle)
                Circle()
                    .fill(Color.white)
                    .frame(width: 27, height: 27)
                    .overlay(
                        Circle()
                            .stroke(Color.gray.opacity(0.8), lineWidth: 1) // visible border
                    )
                    .shadow(color: Color.black.opacity(0.2), radius: 1, x: 0, y: 1)
                    .offset(x: configuration.isOn ? 10 : -10)
                    .animation(.easeInOut(duration: 0.2), value: configuration.isOn)
            }
            .onTapGesture {
                configuration.isOn.toggle()
            }
        }
        .padding(.horizontal)
    }
}
struct BorderedSwitchToggleStyle2: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
                .font(.subheadline)
                .foregroundColor(.black)
            Spacer()
            ZStack {
                // Track
                RoundedRectangle(cornerRadius: 16)
                    .stroke(AppTheme.cardStroke, lineWidth: 1.5)
                    .frame(width: 51, height: 31)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(configuration.isOn ? AppTheme.accent : Color.white)
                    )

                // Thumb
                Circle()
                    .fill(Color.white)
                    .frame(width: 27, height: 27)
                    .overlay(
                        Circle()
                            .stroke(Color.gray.opacity(0.8), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.2), radius: 1, x: 0, y: 1)
                    .offset(x: configuration.isOn ? 10 : -10)
                    .animation(.easeInOut(duration: 0.2), value: configuration.isOn)
            }
            .onTapGesture {
                configuration.isOn.toggle()
            }
        }
        .padding(.vertical, 4)
    }
}
