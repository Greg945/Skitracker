#!/usr/bin/env swift
// Draws the app icon (white mountain, mint ski track, violet peak on cobalt) in all iPhone sizes. Flat and square:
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
let sky = hex(0x3A5BF0), peak = hex(0x7B4DFF), snow = hex(0xFFFFFF), shade = hex(0xC9D3FF), mint = hex(0x3EE0A8), ink = hex(0x14182E)
/// Points: notification, settings, search, home screen.
let sizes = [20, 29, 40, 60]
let canvas = 1024
let outline: CGFloat = 30

func polygon(_ points: [P]) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: points)
    path.closeSubpath()
    return path
}

/// Ski track: starts as a point below the summit and widens towards the viewer.
let track: CGPath = {
    let p = CGMutablePath()
    p.move(to: P(x: 585, y: 300))
    p.addCurve(to: P(x: 676, y: 560), control1: P(x: 612, y: 375), control2: P(x: 680, y: 450))
    p.addCurve(to: P(x: 548, y: 850), control1: P(x: 671, y: 690), control2: P(x: 523, y: 740))
    p.addCurve(to: P(x: 790, y: 1130), control1: P(x: 573, y: 960), control2: P(x: 700, y: 1040))
    p.addLine(to: P(x: 390, y: 1130))
    p.addCurve(to: P(x: 366, y: 850), control1: P(x: 335, y: 1040), control2: P(x: 326, y: 940))
    p.addCurve(to: P(x: 604, y: 560), control1: P(x: 419, y: 730), control2: P(x: 598, y: 690))
    p.addCurve(to: P(x: 585, y: 300), control1: P(x: 609, y: 460), control2: P(x: 588, y: 380))
    p.closeSubpath()
    return p
}()

func draw(pixels size: Int) -> CGImage {
    let g = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.translateBy(x: 0, y: CGFloat(size))
    g.scaleBy(x: CGFloat(size) / CGFloat(canvas), y: -CGFloat(size) / CGFloat(canvas))
    g.setLineWidth(outline)
    g.setLineJoin(.round)
    g.setStrokeColor(ink)
    func shape(_ path: CGPath, _ color: CGColor, outlined: Bool = true) {
        g.addPath(path); g.setFillColor(color); g.fillPath()
        if outlined { g.addPath(path); g.strokePath() }
    }
    g.setFillColor(sky)
    g.fill(CGRect(x: 0, y: 0, width: canvas, height: canvas))
    shape(polygon([P(x: -200, y: 1100), P(x: 235, y: 430), P(x: 700, y: 1100)]), peak)
    let mountain = polygon([P(x: 30, y: 1120), P(x: 585, y: 190), P(x: 1180, y: 1120)])
    shape(mountain, snow)
    g.saveGState()
    g.addPath(mountain); g.clip()
    shape(polygon([P(x: 585, y: 190), P(x: 1180, y: 1120), P(x: 830, y: 1120), P(x: 745, y: 760), P(x: 670, y: 560), P(x: 640, y: 380)]), shade, outlined: false)
    shape(track, mint)
    g.restoreGState()
    g.addPath(mountain); g.strokePath()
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
