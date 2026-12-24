#!/usr/bin/env swift
// Draws the App Store icons from icons/icon_pkg/README.md §1 (scheme A「双层菱形」) as full-bleed 1024 PNGs
// (no rounded corners: iOS applies the mask). Any / Dark are opaque; Tinted is grayscale on transparent.
// Usage: swift scripts/make_app_icons.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let out = root.appendingPathComponent("PRP/Assets.xcassets/AppIcon.appiconset")

func color(_ hex: String, _ a: CGFloat = 1) -> CGColor {
    let v = Int(hex.dropFirst(), radix: 16)!
    return CGColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
}

func diamond(_ c: CGContext, _ pts: [(CGFloat, CGFloat)]) {
    c.beginPath(); c.move(to: CGPoint(x: pts[0].0, y: 1024 - pts[0].1))
    for p in pts.dropFirst() { c.addLine(to: CGPoint(x: p.0, y: 1024 - p.1)) }
    c.closePath()
}

/// bg nil = transparent.
func icon(_ name: String, bg: String?, outer: String, inner: String) throws {
    let info: UInt32 = bg == nil ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
    let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!
    c.setAllowsAntialiasing(true); c.setShouldAntialias(true)
    if let bg { c.setFillColor(color(bg)); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024)) }
    // outer diamond: stroke 64, round join
    diamond(c, [(512, 200), (824, 512), (512, 824), (200, 512)])
    c.setStrokeColor(color(outer)); c.setLineWidth(64); c.setLineJoin(.round); c.strokePath()
    // inner diamond: filled
    diamond(c, [(512, 384), (640, 512), (512, 640), (384, 512)])
    c.setFillColor(color(inner)); c.fillPath()
    let img = c.makeImage()!
    let url = out.appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else { throw NSError(domain: "icon", code: 1) }
    print("wrote", url.path)
}

try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
try icon("AppIcon-1024.png", bg: "#536b4c", outer: "#e0e8ce", inner: "#fffefa")        // Any
try icon("AppIcon-Dark-1024.png", bg: "#1f2a24", outer: "#a7bb8a", inner: "#e0e8ce")   // Dark
try icon("AppIcon-Tinted-1024.png", bg: nil, outer: "#ffffff", inner: "#ffffff")       // Tinted: transparent, white
