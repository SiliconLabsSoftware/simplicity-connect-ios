//
//  SILESLImageOptimizer.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import UIKit

struct SILESLImageOptimizationInfo {
    let originalWidth: Int
    let originalHeight: Int
    let originalSizeKB: Double
    let optimizedWidth: Int
    let optimizedHeight: Int
    let approximateOptimizedSizeKB: Double
    let needsOptimization: Bool
}

enum SILESLImageOptimizer {
    static let maxLongEdge: CGFloat = 640
    static let jpegQuality: CGFloat = 0.75
    
    static func info(for sourceURL: URL) -> SILESLImageOptimizationInfo? {
        guard let data = try? Data(contentsOf: sourceURL),
              let image = UIImage(data: data) else {
            return nil
        }
        
        let originalWidth = Int(image.size.width * image.scale)
        let originalHeight = Int(image.size.height * image.scale)
        let originalSizeKB = Double(data.count) / 1024.0
        let longEdge = CGFloat(max(originalWidth, originalHeight))
        let needsOptimization = longEdge > maxLongEdge
        
        let targetSize = targetPixelSize(for: image)
        let approximateOptimizedSizeKB: Double
        if needsOptimization,
           let optimizedData = renderOptimizedJPEG(from: image, targetSize: targetSize) {
            approximateOptimizedSizeKB = Double(optimizedData.count) / 1024.0
        } else {
            approximateOptimizedSizeKB = originalSizeKB
        }
        
        return SILESLImageOptimizationInfo(
            originalWidth: originalWidth,
            originalHeight: originalHeight,
            originalSizeKB: originalSizeKB,
            optimizedWidth: Int(targetSize.width),
            optimizedHeight: Int(targetSize.height),
            approximateOptimizedSizeKB: approximateOptimizedSizeKB,
            needsOptimization: needsOptimization
        )
    }
    
    static func writeOptimizedVariant(from sourceURL: URL) -> URL? {
        guard let data = try? Data(contentsOf: sourceURL),
              let image = UIImage(data: data) else {
            return nil
        }
        
        let targetSize = targetPixelSize(for: image)
        guard let optimizedData = renderOptimizedJPEG(from: image, targetSize: targetSize) else {
            return nil
        }
        
        let fileWriter = SILFileWriter(exportDirName: "EslDemo", baseLocation: .temporary)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let filePath = fileWriter.getFilePath(withName: "\(baseName)_opt", fileExtension: "jpg")
        guard fileWriter.openFile(filePath: filePath) else {
            return nil
        }
        defer { fileWriter.closeFile() }
        
        guard fileWriter.write(data: optimizedData) else {
            return nil
        }
        
        return fileWriter.getFileUrl(filePath: filePath)
    }
    
    private static func targetPixelSize(for image: UIImage) -> CGSize {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longEdge = max(pixelWidth, pixelHeight)
        
        guard longEdge > maxLongEdge else {
            return CGSize(width: pixelWidth, height: pixelHeight)
        }
        
        let scale = maxLongEdge / longEdge
        return CGSize(width: floor(pixelWidth * scale), height: floor(pixelHeight * scale))
    }
    
    private static func renderOptimizedJPEG(from image: UIImage, targetSize: CGSize) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.jpegData(compressionQuality: jpegQuality)
    }
}
