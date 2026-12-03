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

    let context = CIContext()
    let filter = CIFilter.code128BarcodeGenerator()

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
        let data = Data(string.utf8)
        filter.message = data

        if let outputImage = filter.outputImage {
            let transform = CGAffineTransform(scaleX: 3, y: 3)
            let scaledImage = outputImage.transformed(by: transform)
            if let cgImage = context.createCGImage(scaledImage, from: scaledImage.extent) {
                return UIImage(cgImage: cgImage)
            }
        }
        return nil
    }
}

