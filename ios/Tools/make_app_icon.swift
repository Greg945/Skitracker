#!/usr/bin/env swift
// Draws the app icon (ski poster: white and ice blue peak, red sun, night sky) in all iPhone sizes. Flat and square:
// iOS adds the rounded shape and the dark and tinted look.
//
// Plain files next to CFBundleIcons in Config/Info.plist, not the asset catalog: compiling an icon there starts a
// simulator process, which can hang forever on the development VM and would also block the nightly signature job.
//
//   swift Tools/make_app_icon.swift [output folder]
import AppKit

typealias P = CGPoint
func hex(_ h: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
}

/// Colors as in DesignSystem/Theme.swift.
let night = hex(0x14284F), red = hex(0xD42A34), snow = hex(0xFBFDFF), ice = hex(0xA9CBE0), glacier = hex(0x5F8FB8)
/// Points: notification, settings, search, home screen.
let sizes = [20, 29, 40, 60]
let canvas = 1024

func polygon(_ points: [P]) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: points)
    path.closeSubpath()
    return path
}

func draw(pixels size: Int) -> CGImage {
    let g = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.translateBy(x: 0, y: CGFloat(size))
    g.scaleBy(x: CGFloat(size) / CGFloat(canvas), y: -CGFloat(size) / CGFloat(canvas))
    func shape(_ points: [P], _ color: CGColor) { g.addPath(polygon(points)); g.setFillColor(color); g.fillPath() }
    g.setFillColor(night)
    g.fill(CGRect(x: 0, y: 0, width: canvas, height: canvas))
    g.setFillColor(red)
    g.fillEllipse(in: CGRect(x: 560, y: 130, width: 380, height: 380))
    shape([P(x: -20, y: 1040), P(x: -20, y: 860), P(x: 150, y: 610), P(x: 250, y: 690), P(x: 480, y: 200), P(x: 640, y: 480), P(x: 710, y: 430), P(x: 1044, y: 960), P(x: 1044, y: 1040)], snow)
    shape([P(x: 480, y: 200), P(x: 640, y: 480), P(x: 710, y: 430), P(x: 1044, y: 960), P(x: 1044, y: 1040), P(x: 500, y: 1040), P(x: 570, y: 780), P(x: 450, y: 640), P(x: 525, y: 450)], ice)
    shape([P(x: 640, y: 480), P(x: 710, y: 430), P(x: 1044, y: 960), P(x: 1044, y: 1040), P(x: 830, y: 800)], glacier)
    return g.makeImage()!
}

let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let folder = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1])
    : here.appending(path: "../Skitracker/Resources/AppIcon")
for points in sizes {
    for scale in [2, 3] {
        try NSBitmapImageRep(cgImage: draw(pixels: points * scale)).representation(using: .png, properties: [:])!
            .write(to: folder.appending(path: "AppIcon\(points)x\(points)@\(scale)x.png"))
    }
}
