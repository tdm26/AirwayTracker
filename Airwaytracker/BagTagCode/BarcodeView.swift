//
//  BarcodeView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/8/25.
//

import SwiftUI
import CoreImage.CIFilterBuiltins

struct BarcodeView: View {
    var data: String

    // Creating a CIContext is expensive; share one instead of making a new one
    // every time SwiftUI re-creates this view.
    private static let context = CIContext()

    var body: some View {
        if let image = generateBarcode(from: data) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Text("Invalid barcode")
        }
    }

    func generateBarcode(from string: String) -> UIImage? {
        // Code 128 only supports ASCII; bail out instead of rendering garbage.
        guard !string.isEmpty, let data = string.data(using: .ascii) else { return nil }
        let filter = CIFilter.code128BarcodeGenerator()
        filter.message = data

        if let outputImage = filter.outputImage {
            let transform = CGAffineTransform(scaleX: 3, y: 3)
            let scaledImage = outputImage.transformed(by: transform)
            if let cgImage = Self.context.createCGImage(scaledImage, from: scaledImage.extent) {
                return UIImage(cgImage: cgImage)
            }
        }
        return nil
    }
}

