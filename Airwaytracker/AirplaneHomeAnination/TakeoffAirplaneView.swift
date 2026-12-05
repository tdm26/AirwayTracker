//
//  TakeoffAirplaneView.swift
//  Airwaytrack
//
//  Created by CodeU on 12/27/25.
//

// MARK: - Takeoff Airplane View

import SwiftUI

struct TakeoffAirplaneView: View {

    /// Plane size. The home screen uses a smaller plane inside its header card.
    var planeWidth: CGFloat = 160
    var planeHeight: CGFloat = 110
    /// Y position (in this view) of the plane's center when it sits on the
    /// runway. The old default (-69) drew it above the view, which is why it
    /// overlapped the greeting text on Home.
    var groundY: CGFloat = -69

    @State private var xOffset: CGFloat = -160
    @State private var yOffset: CGFloat = -160
    @State private var angle: Double = 0
    @State private var smokePositions: [CGPoint] = []
    @State private var isClimbing = false
    @State private var screenWidth: CGFloat = 0
    @State private var currentPlaneIndex = 0

    // NEW — lifecycle control
    @State private var isActive = true
    /// Bumped every time the cycle restarts. Delayed steps from an older cycle
    /// check it and bail out, so leaving and returning to the screen no longer
    /// starts a second, overlapping landing/takeoff loop.
    @State private var cycleID = 0

    // ✈️ List of plane image names
    let planeImages = ["airplaneimagev1", "airplaneimagev3", "largepassenger1"]

    let landingX: CGFloat = 0
    let landingY: CGFloat = 0

    let timer = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    var planeImageName: String {
        planeImages[currentPlaneIndex % planeImages.count]
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {

                // Smoke Trail
                if isClimbing {
                    ForEach(smokePositions.indices, id: \.self) { i in
                        Circle()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: 8, height: 8)
                            .position(smokePositions[i])
                    }
                }

                // Plane
                Image(planeImageName)
                    .resizable()
                    .frame(width: planeWidth, height: planeHeight)
                    .rotationEffect(.degrees(angle))
                    .position(
                        x: geo.size.width * 0.3 + xOffset + landingXOffset(for: planeImageName),
                        y: groundY + yOffset + landingYOffset(for: planeImageName)
                    )
                    .onAppear {
                        screenWidth = geo.size.width
                        isActive = true
                        resetAnimation()
                    }
                    .onDisappear {
                        isActive = false
                        cycleID += 1
                    }
            }
            .onReceive(timer) { _ in
                guard isActive, isClimbing else { return }

                // Move the climb one step per tick instead of with a single
                // withAnimation: an animated offset jumps straight to its final
                // value in state, so the smoke trail was drawn off-screen at the
                // destination rather than behind the plane.
                let climbStepX = (screenWidth + 200) / 100   // ~5s at 20 fps
                xOffset += climbStepX
                yOffset -= 2

                let trailX = geo.size.width * 0.3 + xOffset - 10
                let trailY = groundY + yOffset + planeHeight * 0.18

                smokePositions.append(CGPoint(x: trailX, y: trailY))

                if smokePositions.count > 40 {
                    smokePositions.removeFirst()
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - RESET
    func resetAnimation() {
        cycleID += 1
        xOffset = -160
        yOffset = -160
        angle = 0
        smokePositions.removeAll()
        isClimbing = false

        performLanding()
    }

    // MARK: - Landing
    func performLanding() {
        xOffset = -200
        yOffset = -30
        angle = landingAngle(for: planeImageName)
        isClimbing = false
        smokePositions.removeAll()

        withAnimation(.easeInOut(duration: 3)) {
            xOffset = landingX
            yOffset = landingY
        }

        let cycle = cycleID
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            guard isActive, cycle == cycleID else { return }
            startTakeoffSequence()
        }
    }

    func landingAngle(for imageName: String) -> Double {
        switch imageName {
        case "largepassenger1": return 1
        case "airplaneimagev3": return 6
        case "airplaneimagev1": return 6
        default: return 0
        }
    }

    // MARK: - Takeoff
    func startTakeoffSequence() {
        withAnimation(.easeInOut(duration: 2)) {
            angle = -18
            xOffset += screenWidth * 0.3
            yOffset -= 10
        }

        let cycle = cycleID
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard isActive, cycle == cycleID else { return }

            isClimbing = true   // the timer now moves the plane and lays the trail

            DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) {
                guard isActive, cycle == cycleID else { return }

                currentPlaneIndex = (currentPlaneIndex + 1) % planeImages.count
                performLanding()
            }
        }
    }

    // MARK: - Plane Offsets
    func landingXOffset(for imageName: String) -> CGFloat {
        switch imageName {
        case "largepassenger1": return -6 * (planeWidth / 160)
        default: return 0
        }
    }

    func landingYOffset(for imageName: String) -> CGFloat {
        switch imageName {
        case "largepassenger1": return -17 * (planeHeight / 110)
        default: return 0
        }
    }
}
