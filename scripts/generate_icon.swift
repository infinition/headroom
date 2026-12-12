#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let outPNG = args.count > 1 ? args[1] : "icon_1024.png"

let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("Failed to create CGContext")
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Outer macOS squircle background
let insetRect = rect.insetBy(dx: 72, dy: 72)
let bgPath = CGPath(roundedRect: insetRect, cornerWidth: 196, cornerHeight: 196, transform: nil)

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

let bgColors = [
    CGColor(red: 0.11, green: 0.14, blue: 0.21, alpha: 1.0),
    CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0)
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: 0, y: CGFloat(size)),
        end: CGPoint(x: CGFloat(size), y: 0),
        options: []
    )
}

// Soft ambient teal glow behind the gauge
let glowCenter = CGPoint(x: 512, y: 540)
let glowColors = [
    CGColor(red: 0.18, green: 0.80, blue: 0.68, alpha: 0.26),
    CGColor(red: 0.28, green: 0.52, blue: 0.96, alpha: 0.10),
    CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 0.0)
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.55, 1.0]) {
    ctx.drawRadialGradient(
        glow,
        startCenter: glowCenter,
        startRadius: 20,
        endCenter: glowCenter,
        endRadius: 430,
        options: []
    )
}
ctx.restoreGState()

// Crisp outer hairline rim
ctx.saveGState()
ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
ctx.setLineWidth(6)
ctx.strokePath()
ctx.restoreGState()

// Inner silicon die frame (subtle glass plate)
let chipRect = CGRect(x: 222, y: 222, width: 580, height: 580)
let chipPath = CGPath(roundedRect: chipRect, cornerWidth: 112, cornerHeight: 112, transform: nil)
ctx.saveGState()
ctx.addPath(chipPath)
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.045))
ctx.fillPath()
ctx.addPath(chipPath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

// Unified memory vertical column gauge (3 stacked precision bars showing used + headroom)
let barWidth: CGFloat = 392
let barX: CGFloat = (CGFloat(size) - barWidth) / 2.0

// Top "headroom" clear ceiling bar (dashed subtle outline showing available space)
let topBar = CGRect(x: barX, y: 588, width: barWidth, height: 116)
let topPath = CGPath(roundedRect: topBar, cornerWidth: 34, cornerHeight: 34, transform: nil)
ctx.saveGState()
ctx.addPath(topPath)
ctx.setFillColor(CGColor(red: 0.24, green: 0.86, blue: 0.68, alpha: 0.10))
ctx.fillPath()
ctx.addPath(topPath)
ctx.setStrokeColor(CGColor(red: 0.34, green: 0.90, blue: 0.72, alpha: 0.72))
ctx.setLineWidth(6)
ctx.setLineDash(phase: 0, lengths: [18, 14])
ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])
ctx.restoreGState()

// Middle active GPU/wired bar (vibrant cyan-teal gradient)
let midBar = CGRect(x: barX, y: 444, width: barWidth, height: 116)
let midPath = CGPath(roundedRect: midBar, cornerWidth: 34, cornerHeight: 34, transform: nil)
ctx.saveGState()
ctx.addPath(midPath)
ctx.clip()
let midColors = [
    CGColor(red: 0.16, green: 0.80, blue: 0.70, alpha: 1.0),
    CGColor(red: 0.24, green: 0.66, blue: 0.94, alpha: 1.0)
] as CFArray
if let midGrad = CGGradient(colorsSpace: colorSpace, colors: midColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        midGrad,
        start: CGPoint(x: midBar.minX, y: midBar.midY),
        end: CGPoint(x: midBar.maxX, y: midBar.midY),
        options: []
    )
}
ctx.restoreGState()

// Bottom app memory bar (indigo-blue gradient)
let botBar = CGRect(x: barX, y: 300, width: barWidth, height: 116)
let botPath = CGPath(roundedRect: botBar, cornerWidth: 34, cornerHeight: 34, transform: nil)
ctx.saveGState()
ctx.addPath(botPath)
ctx.clip()
let botColors = [
    CGColor(red: 0.36, green: 0.48, blue: 0.96, alpha: 1.0),
    CGColor(red: 0.56, green: 0.42, blue: 0.96, alpha: 1.0)
] as CFArray
if let botGrad = CGGradient(colorsSpace: colorSpace, colors: botColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        botGrad,
        start: CGPoint(x: botBar.minX, y: botBar.midY),
        end: CGPoint(x: botBar.maxX, y: botBar.midY),
        options: []
    )
}
ctx.restoreGState()

// Subtle specular highlight on filled bars
for barPath in [midPath, botPath] {
    ctx.saveGState()
    ctx.addPath(barPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(3)
    ctx.strokePath()
    ctx.restoreGState()
}

// Small thermal status indicator dot in top-right of inner plate
let dotRect = CGRect(x: chipRect.maxX - 88, y: chipRect.maxY - 88, width: 32, height: 32)
ctx.saveGState()
ctx.setFillColor(CGColor(red: 0.28, green: 0.90, blue: 0.66, alpha: 0.96))
ctx.fillEllipse(in: dotRect)
ctx.restoreGState()

guard let cgImg = ctx.makeImage() else { fatalError("Failed to create image") }
let rep = NSBitmapImageRep(cgImage: cgImg)
guard let pngData = rep.representation(using: .png, properties: [:]) else { fatalError("Failed to encode PNG") }
try pngData.write(to: URL(fileURLWithPath: outPNG))
print("Generated icon PNG: \(outPNG)")
