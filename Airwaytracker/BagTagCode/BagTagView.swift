//
//  BagTagView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/10/25.
//

import SwiftUI
enum NumberStyleOption: Int {
    case plain, outlined, filled
}

struct BagTagView: View {
    @AppStorage("passengerName") private var passengerName = "AUSTIN / ELIZABETH"
    @AppStorage("origin") private var origin = "FWA"
    @AppStorage("locationName") private var locationName: String = "Fort Wayne, IN"
    @AppStorage("destination") private var destination = "ORD"
    @AppStorage("sortCode1") private var sortCode1 = "3410"
    @AppStorage("sortCode2") private var sortCode2 = "2303"
    @AppStorage("departureDate") private var departureDate: String = "21 MAY"
    @AppStorage("arrivalDate") private var arrivalDate: String = "22 MAY"
    @AppStorage("skd1") private var skd1 = "1640"
    @AppStorage("skd2") private var skd2 = "1020"
    @AppStorage("isPriority") private var isPriority = true

    // Custom enum stored via rawValue
    @AppStorage("numberStyleRawValue") private var numberStyleRawValue = NumberStyleOption.filled.rawValue
    var numberStyle: NumberStyleOption {
        get { NumberStyleOption(rawValue: numberStyleRawValue) ?? .filled }
        set { numberStyleRawValue = newValue.rawValue }
    }

    @AppStorage("showSettings") private var showSettings = false
    @State private var showDescriptionFor: DescriptionField?

    @State private var tappedFrame: CGRect = .zero

    // Added features stored persistently
    @AppStorage("useRealisticBarcode") private var useRealisticBarcode = true
    @AppStorage("baggageSerial") private var baggageSerial = "AA7001855606"
    @AppStorage("barcodeNumber") var barcodeNumber: String = "99855606"
    @AppStorage("useUTC") private var useUTC = false
    @AppStorage("use24Hour") private var use24Hour = true
    @AppStorage("pnrCode") private var pnrCode: String = "KVZXLL"

    enum DescriptionField: Identifiable {
        case none, passengerName, origin, destination, sortCode1,pnr, sortCode2, departureDate,arrivalDate, skd1, skd2, priority, barcodeAccuracy, baggageSerial,barcodeNumber,locationName, timeFormat
        var id: Int { hashValue }
    }

    var body: some View {
        
        ScrollView {
            VStack(spacing: 20) {
                BagTagReaderCard()

                Toggle("Show Tag Settings", isOn: $showSettings)
                    .toggleStyle(BorderedSwitchToggleStyle())
                    .glassCard(padding: 14)
                
                if showSettings {
                    VStack(spacing: 12) {
                        Group {
                            TextField("PNR Code", text: $pnrCode)
                            TextField("Passenger Name", text: $passengerName)
                            TextField("Origin Airport", text: $origin)
                            TextField("Location Name", text: $locationName)
                            TextField("Destination Airport", text: $destination)
                            TextField("Sortation Code 1", text: $sortCode1)
                            TextField("Sortation Code 2", text: $sortCode2)
                            TextField("Departure Date (e.g., 21 MAY)", text: $departureDate)
                            TextField("Arrival Date (e.g., 22 MAY)", text: $arrivalDate)
                        }
                        .padding(10)
                        .background(Color.white)
                        .cornerRadius(AppTheme.Radius.control)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                                .stroke(AppTheme.cardStroke, lineWidth: 1)
                        )
                        .foregroundColor(.black)
                        .font(.body)
                        
                        // Times
                        HStack {
                            Text("SKD Time 1")
                                .foregroundColor(.black)
                            Spacer()
                            TextField("1640", text: $skd1)
                                .frame(width: 60)
                                .padding(8)
                                .background(Color.white)
                                .cornerRadius(10)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(AppTheme.cardStroke, lineWidth: 1)
                                )
                                .foregroundColor(.black)
                                .keyboardType(.numberPad)
                        }
                        
                        HStack {
                            Text("SKD Time 2")
                                .foregroundColor(.black)
                            Spacer()
                            TextField("1020", text: $skd2)
                                .frame(width: 60)
                                .padding(8)
                                .background(Color.white)
                                .cornerRadius(10)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(AppTheme.cardStroke, lineWidth: 1)
                                )
                                .foregroundColor(.black)
                                .keyboardType(.numberPad)
                        }
                        
                        Toggle("Priority Bag", isOn: $isPriority)
                            .foregroundColor(.black)
                            .toggleStyle(BorderedSwitchToggleStyle2())
                        
                        Picker("Number Style", selection: $numberStyleRawValue) {
                            Text("Plain").tag(NumberStyleOption.plain.rawValue)
                            Text("Outlined").tag(NumberStyleOption.outlined.rawValue)
                            Text("Filled").tag(NumberStyleOption.filled.rawValue)
                        }
                        .pickerStyle(SegmentedPickerStyle())
                        .padding(6)
                        .background(AppTheme.subtleFill)
                        .cornerRadius(AppTheme.Radius.control)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                                .stroke(AppTheme.cardStroke, lineWidth: 1)
                        )
                        .padding(.horizontal)
                        
                        Toggle("Use Realistic Barcode Pattern", isOn: $useRealisticBarcode)
                            .foregroundColor(.black)
                            .toggleStyle(BorderedSwitchToggleStyle2())
                        
                        TextField("Barcode Number", text: $barcodeNumber)
                            .keyboardType(.numberPad)
                            .padding(10)
                            .background(Color.white)
                            .cornerRadius(AppTheme.Radius.control)
                            .overlay(
                                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                                    .stroke(AppTheme.cardStroke, lineWidth: 1)
                            )
                            .foregroundColor(.black)
                        
                        TextField("Baggage Tag Serial", text: $baggageSerial)
                            .padding(10)
                            .background(Color.white)
                            .cornerRadius(AppTheme.Radius.control)
                            .overlay(
                                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                                    .stroke(AppTheme.cardStroke, lineWidth: 1)
                            )
                            .foregroundColor(.black)
                        
                        HStack {
                            Toggle("Use UTC Time", isOn: $useUTC)
                                .foregroundColor(.black)
                                .toggleStyle(BorderedSwitchToggleStyle2())
                            
                            Toggle("24 Hour Format", isOn: $use24Hour)
                                .foregroundColor(.black)
                                .toggleStyle(BorderedSwitchToggleStyle2())
                        }
                    }
                    .glassCard()
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                
                // Back Side (interactive)
                VStack(spacing: 10) {
                    SectionHeader("Back Side", systemImage: "tag")
                    
                    bagTagSide(interactive: true)
                        .padding(1)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                            .stroke(AppTheme.cardStroke, lineWidth: 1))
                        .shadow(color: AppTheme.cardShadow, radius: 12, x: 0, y: 6)
                }
                
                // Front Side (non-interactive)
                VStack(spacing: 10) {
                    SectionHeader("Front Side", systemImage: "tag.fill")
                    
                    bagTagSide(interactive: false)
                        .padding(1)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                            .stroke(AppTheme.cardStroke, lineWidth: 1))
                        .shadow(color: AppTheme.cardShadow, radius: 12, x: 0, y: 6)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .coordinateSpace(name: "BagTagSpace")
        .navigationTitle("Bag Tag")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        // The bag tag is drawn like a printed paper tag (black ink on white), so this
        // screen always uses light colors. In Dark Mode the black labels were on black.
        .background(AppBackground())
        .environment(\.colorScheme, .light)
        .animation(AppTheme.Motion.spring, value: showSettings)
        
        if let field = showDescriptionFor {
            VStack(spacing: 12) {
                Text(localizing: title(for: field))
                    .font(.headline)
                    .foregroundColor(.blue)
                    .frame(width: 340, alignment: .leading)
                
                Text(localizing: message(for: field))
                    .font(.body)
                    .frame(width: 340, alignment: .leading)
                
                Button("Close") {
                    withAnimation { showDescriptionFor = nil }
                }
                .foregroundColor(.red)
            }
            .padding()                                            // give some internal padding
            .background(Color.white)                             // solid white background
            .cornerRadius(8)                                     // rounded corners
            .overlay(                                            // 1pt gray border
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.gray.opacity(0.5), lineWidth: 2)
            )
            .shadow(color: Color.black.opacity(0.2), radius: 4, x: 0, y: 2)  // subtle drop-shadow
            .environment(\.colorScheme, .light)                 // white card: keep text dark
            .transition(.scale.combined(with: .opacity))
        }
    }
       
       
                   



    func bagTagSide(interactive: Bool) -> some View {
        VStack(spacing: 8) {
            // Top row
            HStack {
                Text("American Airlines")
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(.red)
                Spacer()
                Image("airport-taglogon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
            }

            Text("PNR : \(pnrCode)")
                       .font(.subheadline)
                       .bold()
                       .foregroundColor(.gray)
                       .frame(maxWidth: .infinity, alignment: .leading)

                   // The tag is always printed on white, so use fixed ink colours:
                   // .primary turned the passenger name white-on-white in Dark Mode.
                   tappableText(passengerName, font: .subheadline, field: .passengerName, interactive: interactive)
                       .frame(maxWidth: .infinity, alignment: .leading)
                       .foregroundColor(.black)


            Spacer().frame(height: 10)

            // Top sortation info
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    tappableText(origin, font: .system(size: 28, weight: .black), field: .origin, interactive: interactive)
                        .foregroundColor(.blue)
                    Text(locationName)
                        .font(.footnote)
                        .foregroundColor(.gray)
                    if isPriority && interactive {
                        tappableText("Priority", font: .footnote.bold(), field: .priority, interactive: interactive)
                            .foregroundColor(.red)
                    } else if isPriority {
                        Text("Priority")
                            .bold()
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                    Text("AA")
                        .bold()
                        .foregroundColor(.black)
                }
                Spacer()
                tappableText(sortCode1, font: .title, field: .sortCode1, interactive: interactive)
                    .foregroundColor(.black)
            }

            HStack {
                tappableText("SKD \(formattedTime(from: skd1))", font: .caption, field: .skd1, interactive: interactive)
                    .foregroundColor(.gray)
                Spacer()
                tappableText(departureDate, font: .caption, field: .departureDate, interactive: interactive)
                       .foregroundColor(.gray)
                   
               }
            Divider().padding(.vertical, 4)

            // Destination info
            HStack {
                tappableText(destination, font: .system(size: 28, weight: .black), field: .destination, interactive: interactive)
                    .foregroundColor(.blue)
                Spacer()
                Group {
                    switch numberStyle {
                    case .plain:
                        Text("3")
                            .font(.system(size: 56, weight: .bold))
                            .foregroundColor(.black)
                        
                    case .outlined:
                        Text("3")
                            .font(.system(size: 56, weight: .bold))
                            .frame(width: 40, height: 48)
                            .background(Color.clear)
                            .foregroundColor(.black)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.black, lineWidth: 2)
                            )
                        
                    case .filled:
                        Text("3")
                            .font(.system(size: 45, weight: .bold))
                            .frame(width: 40, height: 48)
                            .background(Color.black)
                            .foregroundColor(.white)
                    }
                }
            }

            HStack {
                Text("AA")
                    .bold()
                    .foregroundColor(.black)
                Spacer()
                tappableText(sortCode2, font: .title, field: .sortCode2, interactive: interactive)
                    .foregroundColor(.black)
            }

            HStack {
                tappableText("SKD \(formattedTime(from: skd2))", font: .caption, field: .skd2, interactive: interactive)
                    .foregroundColor(.gray)
                Spacer()
                
                    tappableText(arrivalDate, font: .caption, field: .arrivalDate, interactive: interactive)
                        .foregroundColor(.gray)
                }

            Divider().padding(.vertical, 8)

          
            // Barcodes on main back tag
            VStack(spacing: 4) {
                Text(barcodeNumber)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundColor(.black)

                // Bars used to be re-randomised on every redraw, so the barcode
                // flickered while typing in the settings. A realistic barcode now
                // encodes the actual barcode number (Code 128).
                if useRealisticBarcode {
                    BarcodeView(data: barcodeNumber)
                        .frame(height: 30)
                } else {
                    HStack(spacing: 1) {
                        ForEach(0..<60, id: \.self) { i in
                            Rectangle()
                                .fill(i % 2 == 0 ? Color.black : Color.clear)
                                .frame(width: 2, height: 30)
                        }
                    }
                }
            }

            .padding(.top, 4)

            VStack(spacing: 4) {
                Text("7001855606")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundColor(.black)

                VStack(spacing: 1) {
                    ForEach(0..<40, id: \.self) { i in
                        Rectangle()
                            .fill(barcodeFill(for: i, seed: "7001855606", realistic: useRealisticBarcode))
                            .frame(height: 2)
                            .frame(maxWidth: 230)
                    }
                }
            }
            .padding(.top, 6)

            // Back-side peel-off sticky tags at bottom (only if back side)
            if !interactive {
                VStack(spacing: 12) {
                    
                    stickyTagView()
                    stickyTagView()
                }
                .padding(.top, 10)
            }
        }
        .frame(width: 260)
        .padding()
        .background(Color.white)
        .cornerRadius(12)
        .shadow(radius: 4)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.gray.opacity(0.3), lineWidth: 1)
        )
    }

    // Barcode helper for the decorative bar patterns. Bars are derived from a
    // seed string so the pattern is stable between redraws (Bool.random() made
    // the bars flicker on every state change).
    func barcodeFill(for index: Int, seed: String, realistic: Bool) -> Color {
        if !realistic {
            return index.isMultiple(of: 2) ? Color.black : Color.white
        }
        var hash: UInt64 = 1469598103934665603 // FNV-1a
        for byte in "\(seed)#\(index)".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return hash & 1 == 0 ? Color.black : Color.white
    }

    @ViewBuilder
    func stickyTagView() -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // HStack with vertical "American" over "Airlines" on left, barcode on right
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("American")
                        .font(.caption)
                        .bold()
                        .foregroundColor(.red)
                    Text("Airlines")
                        .font(.caption)
                        .bold()
                        .foregroundColor(.red)
                }
                .frame(minWidth: 80, alignment: .leading)
                
                // Barcode fills remaining space
                HStack(spacing: 1) {
                    ForEach(0..<40, id: \.self) { i in
                        Rectangle()
                            .fill(barcodeFill(for: i, seed: baggageSerial, realistic: useRealisticBarcode))
                            .frame(width: 2, height: 36)
                    }
                }
                .frame(maxWidth: .infinity)

            }
            
            // Baggage serial below barcode, aligned left
            Text(baggageSerial)
                .font(.caption2.monospacedDigit())
                .bold()
                .foregroundColor(.black)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 20)  // Add some space from the right edge
                .lineLimit(1)
                .minimumScaleFactor(0.5)

        }
        .padding(8)
        .frame(width: 240)
        .background(Color(white: 0.95))
        .cornerRadius(6)
        .shadow(radius: 1)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.gray.opacity(0.4), lineWidth: 1)
        )
    }

    func tappableText(_ text: String, font: Font, field: DescriptionField, interactive: Bool) -> some View {
        Group {
            if interactive {
                Text(text).font(font)
                    .onTapGesture {
                        if !showSettings { // FIX: prevent popup when settings open
                            showDescriptionFor = field
                        }
                    }
            } else {
                Text(text).font(font)
            }
        }
    }

    // Helper to format SKD time strings based on toggles:
    func formattedTime(from timeStr: String) -> String {
        // Expect timeStr like "1640" = 16:40 in HHmm format
        let formatter = DateFormatter()
        // Without a fixed locale, a phone set to 12-hour time can't read "1640".
        formatter.locale = Locale(identifier: "en_US_POSIX")
        // Today, so the UTC time is right in summer and in winter.
        formatter.defaultDate = Date()
        formatter.dateFormat = "HHmm"
        
        guard let date = formatter.date(from: timeStr) else {
            return timeStr // fallback to raw if parse fails
        }
        
        // Output format respecting 12h/24h toggle
        // (The UTC switch used to change the zone for reading and writing alike,
        // so the time never moved.)
        formatter.dateFormat = use24Hour ? "HH:mm" : "h:mm a"
        if useUTC { formatter.timeZone = TimeZone(identifier: "UTC") }
        
        return formatter.string(from: date)
    }

    func title(for field: DescriptionField) -> String {
        switch field {
        case .passengerName: return "Passenger Name"
        case .origin: return "Origin Airport Code"
        case .destination: return "Destination Airport Code"
        case .sortCode1: return "Sortation Code 1"
        case .sortCode2: return "Sortation Code 2"
        case .departureDate: return "Date"
        case .arrivalDate: return "Date"
        case .skd1: return "Scheduled Time 1"
        case .skd2: return "Scheduled Time 2"
        case .priority: return "Priority Bag"
        case .barcodeAccuracy: return "Barcode Accuracy Option"
        case .baggageSerial: return "Baggage Tag Serial Number"
        case .barcodeNumber: return ""
        case .timeFormat: return "Time Zone & Format"
        case .locationName: return "Full city name"
        case .pnr: return "PNR Number"
        case .none: return ""
        }
    }

    func message(for field: DescriptionField) -> String {
        switch field {
        case .passengerName:
            return "The full name of the passenger traveling with the bag."
        case .origin:
            return "The airport code representing the origin of the journey."
        case .destination:
            return "The destination airport code for the bag."
        case .sortCode1, .sortCode2:
            return "Used for airline baggage handling and routing."
        case .departureDate:
            return "Flight or check-in date."
        case .arrivalDate:
            return "Flight or check-in date."
        case .skd1, .skd2:
            return "Scheduled departure/arrival times."
        case .priority:
            return "Marks the bag for priority handling."
        case .barcodeAccuracy:
            return "Toggle between realistic barcode patterns or fully random patterns."
        case .baggageSerial:
            return "Enter the baggage tag serial number shown on the sticky tag on the back."
        case .barcodeNumber:
            return "Toggle between UTC/local time and 12h/24h formats for scheduled times."
        case .locationName:
            return "The city the bag started from."
        case .timeFormat:
            return "Toggle between UTC/local time and 12h/24h formats for scheduled times."
        case .pnr:
            return "The six-character booking code. The airline uses it to look up the trip."
        case .none:
            return ""
            
        }
    }
}

struct BagTagView_Previews: PreviewProvider {
    static var previews: some View {
        BagTagView()
    }
}

