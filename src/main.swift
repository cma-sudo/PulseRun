import AppKit
import CoreGraphics
import Darwin
import Foundation
import IOKit.ps
import SwiftUI

// MARK: - Configuration

private let appBundlePath = "/Applications/PulseRun.app"
private let launchAgentLabel = "io.github.cmasudo.pulserun"
private let companionPrefKey = "selectedCompanion"
private let showPercentPrefKey = "showPercentInBar"
private let paceProfilePrefKey = "animationPaceProfile"

enum PaceProfile: String, CaseIterable, Identifiable {
    case calm = "Calm"
    case normal = "Normal"
    case brisk = "Fast"

    var id: String { rawValue }

    var intervalMultiplier: Double {
        switch self {
        case .calm:   return 1.35
        case .normal: return 1.00
        case .brisk:  return 0.70
        }
    }
}

// MARK: - Dark Minimalist Cockpit Palette

private enum CockpitTheme {
    static let bg = Color(red: 0.067, green: 0.075, blue: 0.090)          // #111317
    static let surface = Color(red: 0.106, green: 0.118, blue: 0.141)     // #1B1E24
    static let inset = Color(red: 0.086, green: 0.096, blue: 0.116)       // #16181D
    static let border = Color.white.opacity(0.08)
    static let inkPrimary = Color(red: 0.961, green: 0.969, blue: 0.980)  // #F5F7FA
    static let inkSecondary = Color(red: 0.549, green: 0.573, blue: 0.624)// #8C929F
    static let accentRed = Color(red: 0.910, green: 0.129, blue: 0.153)   // #E82127
    static let accentAmber = Color(red: 0.960, green: 0.580, blue: 0.160) // #F59429
}

enum CompanionKind: String, CaseIterable, Identifiable {
    case khn = "Khn"
    case klek = "Klek"
    case duo = "Duo"
    case sleepToken = "Sleep Token"
    case cat = "Cat"
    case dog = "Dog"
    case runner = "Runner"
    case car = "Car"

    var id: String { rawValue }

    var isBand: Bool {
        self == .khn || self == .klek || self == .duo || self == .sleepToken
    }
}

enum TopSortMode: String {
    case cpu = "CPU"
    case ram = "RAM"
}

struct ProcessEntry: Identifiable, Equatable {
    let id: Int
    let pid: Int
    let name: String
    let cpuPercent: Double
    let memoryMB: Double
}

// MARK: - Procedural Retina Vector Sprite Renderer (Zero External Assets)

final class CompanionSprites {
    static let shared = CompanionSprites()

    private var cache: [CompanionKind: [NSImage]] = [:]
    private var sleepCache: [CompanionKind: NSImage] = [:]

    struct RGBA {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat

        func lerped(to other: RGBA, t: CGFloat) -> RGBA {
            let k = max(0, min(1, t))
            return RGBA(
                r: r + (other.r - r) * k,
                g: g + (other.g - g) * k,
                b: b + (other.b - b) * k,
                a: a + (other.a - a) * k
            )
        }

        var cgColor: CGColor {
            NSColor(red: r, green: g, blue: b, alpha: a).cgColor
        }
    }

    struct SigilPalette {
        let glow: RGBA
        let core: RGBA
        let crown: RGBA

        func lerped(to other: SigilPalette, t: CGFloat) -> SigilPalette {
            SigilPalette(
                glow: glow.lerped(to: other.glow, t: t),
                core: core.lerped(to: other.core, t: t),
                crown: crown.lerped(to: other.crown, t: t)
            )
        }

        static let eras: [SigilPalette] = [
            // 0: Lunar silver
            SigilPalette(
                glow:  RGBA(r: 0.76, g: 0.84, b: 0.96, a: 0.68),
                core:  RGBA(r: 0.96, g: 0.97, b: 1.00, a: 1.00),
                crown: RGBA(r: 0.86, g: 0.91, b: 0.99, a: 1.00)
            ),
            // 1: Abyssal cyan
            SigilPalette(
                glow:  RGBA(r: 0.24, g: 0.80, b: 0.94, a: 0.84),
                core:  RGBA(r: 0.88, g: 0.98, b: 1.00, a: 1.00),
                crown: RGBA(r: 0.34, g: 0.88, b: 0.98, a: 1.00)
            ),
            // 2: Warm luminous gold
            SigilPalette(
                glow:  RGBA(r: 0.94, g: 0.74, b: 0.30, a: 0.86),
                core:  RGBA(r: 1.00, g: 0.96, b: 0.86, a: 1.00),
                crown: RGBA(r: 0.97, g: 0.80, b: 0.36, a: 1.00)
            ),
            // 3: Emerald & gilded crown
            SigilPalette(
                glow:  RGBA(r: 0.18, g: 0.78, b: 0.54, a: 0.84),
                core:  RGBA(r: 0.88, g: 0.99, b: 0.93, a: 1.00),
                crown: RGBA(r: 0.95, g: 0.78, b: 0.36, a: 1.00)
            ),
            // 4: Amethyst twilight
            SigilPalette(
                glow:  RGBA(r: 0.68, g: 0.42, b: 0.96, a: 0.84),
                core:  RGBA(r: 0.95, g: 0.92, b: 1.00, a: 1.00),
                crown: RGBA(r: 0.82, g: 0.58, b: 1.00, a: 1.00)
            )
        ]

        static let crimsonPeak = SigilPalette(
            glow:  RGBA(r: 0.95, g: 0.14, b: 0.22, a: 0.92),
            core:  RGBA(r: 1.00, g: 0.91, b: 0.92, a: 1.00),
            crown: RGBA(r: 0.98, g: 0.24, b: 0.30, a: 1.00)
        )

        static func blended(colorPhase: Double, cpuPercent: Double) -> SigilPalette {
            let count = eras.count
            let wrapped = colorPhase.truncatingRemainder(dividingBy: Double(count))
            let positive = wrapped < 0 ? wrapped + Double(count) : wrapped
            let idxA = Int(floor(positive)) % count
            let idxB = (idxA + 1) % count
            let rawT = positive - floor(positive)
            let smoothT = CGFloat(0.5 - 0.5 * cos(rawT * .pi))
            let base = eras[idxA].lerped(to: eras[idxB], t: smoothT)

            let heat = CGFloat(max(0.0, min(1.0, (cpuPercent - 55.0) / 30.0)))
            return heat > 0.001 ? base.lerped(to: crimsonPeak, t: heat) : base
        }
    }

    private init() {
        for kind in CompanionKind.allCases {
            if kind == .sleepToken {
                cache[kind] = []
                sleepCache[kind] = renderSleepTokenFrame(phase: 0.75, colorPhase: 0.0, cpuPercent: 0)
            } else {
                let frameCount = kind.isBand ? 24 : 8
                cache[kind] = (0..<frameCount).map { renderFrame(kind: kind, phase: Double($0) / Double(frameCount), sleeping: false) }
                sleepCache[kind] = renderFrame(kind: kind, phase: 0.0, sleeping: true)
            }
        }
    }

    func frames(for kind: CompanionKind) -> [NSImage] {
        cache[kind] ?? []
    }

    func renderSleepTokenFrame(phase: Double, colorPhase: Double, cpuPercent: Double) -> NSImage {
        let palette = SigilPalette.blended(colorPhase: colorPhase, cpuPercent: cpuPercent)
        let img = NSImage(size: NSSize(width: 26, height: 20), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            Self.drawSleepTokenSigil(ctx: ctx, phase: phase, palette: palette)
            return true
        }
        img.isTemplate = false
        return img
    }

    static func drawSleepTokenSigil(ctx: CGContext, phase: Double, palette: SigilPalette) {
        let cx: CGFloat = 13.0
        let archCenterY: CGFloat = 10.6
        let archR: CGFloat = 2.65

        let glowColor = palette.glow.cgColor
        let coreColor = palette.core.cgColor
        let crownAccent = palette.crown.cgColor

        func seg(_ start: Double, _ end: Double) -> CGFloat {
            if phase <= start { return 0 }
            if phase >= end { return 1 }
            let u = (phase - start) / (end - start)
            return CGFloat(u * u * u * (u * (u * 6.0 - 15.0) + 10.0))
        }

        let fadeAlpha: CGFloat = phase > 0.84 ? CGFloat(max(0.0, 1.0 - (phase - 0.84) / 0.16)) : 1.0
        let holdGlow: CGFloat = (phase >= 0.68 && phase <= 0.86) ? CGFloat(sin(((phase - 0.68) / 0.18) * .pi)) : 0.0

        func roofY(atDx dx: CGFloat) -> CGFloat {
            let t = (dx - 4.1) / (10.8 - 4.1)
            return 18.2 + t * (11.4 - 18.2)
        }

        func addLine(_ path: CGMutablePath, from p0: CGPoint, to p1: CGPoint, progress t: CGFloat) {
            guard t > 0 else { return }
            path.move(to: p0)
            path.addLine(to: CGPoint(x: p0.x + (p1.x - p0.x) * t, y: p0.y + (p1.y - p0.y) * t))
        }

        let ghost = CGMutablePath()
        ghost.move(to: CGPoint(x: cx - archR, y: 1.1))
        ghost.addLine(to: CGPoint(x: cx - archR, y: archCenterY))
        ghost.addArc(center: CGPoint(x: cx, y: archCenterY), radius: archR, startAngle: .pi, endAngle: 0, clockwise: true)
        ghost.addLine(to: CGPoint(x: cx + archR, y: 1.1))
        for side in [-1.0, 1.0] as [CGFloat] {
            let peakX = cx + side * 4.1
            let outX = cx + side * 7.25
            let midX = cx + side * 5.65
            ghost.move(to: CGPoint(x: peakX, y: 18.2)); ghost.addLine(to: CGPoint(x: cx + side * 10.8, y: 11.4))
            ghost.move(to: CGPoint(x: peakX, y: 18.2)); ghost.addLine(to: CGPoint(x: peakX, y: 3.0))
            ghost.move(to: CGPoint(x: midX, y: roofY(atDx: 5.65))); ghost.addLine(to: CGPoint(x: midX, y: 5.4))
            ghost.move(to: CGPoint(x: outX, y: roofY(atDx: 7.25))); ghost.addLine(to: CGPoint(x: outX, y: 1.6))
            ghost.move(to: CGPoint(x: outX, y: roofY(atDx: 7.25) - 0.1)); ghost.addLine(to: CGPoint(x: cx - side * 4.1, y: 3.0))
        }
        ctx.saveGState()
        ctx.setStrokeColor(coreColor.copy(alpha: 0.14) ?? coreColor)
        ctx.setLineWidth(0.95)
        ctx.addPath(ghost)
        ctx.strokePath()
        ctx.restoreGState()

        guard fadeAlpha > 0.01 else { return }

        ctx.saveGState()
        ctx.setAlpha(fadeAlpha)

        let drawn = CGMutablePath()
        let pLegs = seg(0.00, 0.14)
        let pArch = seg(0.10, 0.24)
        for side in [-1.0, 1.0] as [CGFloat] {
            addLine(drawn, from: CGPoint(x: cx + side * archR, y: 1.1), to: CGPoint(x: cx + side * archR, y: archCenterY), progress: pLegs)
        }
        if pArch > 0 {
            let halfSweep = (.pi / 2.0) * pArch
            drawn.move(to: CGPoint(x: cx - archR, y: archCenterY))
            drawn.addArc(center: CGPoint(x: cx, y: archCenterY), radius: archR, startAngle: .pi, endAngle: .pi - halfSweep, clockwise: true)
            drawn.move(to: CGPoint(x: cx + archR, y: archCenterY))
            drawn.addArc(center: CGPoint(x: cx, y: archCenterY), radius: archR, startAngle: 0, endAngle: halfSweep, clockwise: false)
        }

        let pX = seg(0.30, 0.48)
        let pRoof = seg(0.42, 0.58)
        let pInner = seg(0.50, 0.64)
        let pMid = seg(0.54, 0.67)
        let pOuter = seg(0.58, 0.70)

        for side in [-1.0, 1.0] as [CGFloat] {
            let peakX = cx + side * 4.1
            let midX = cx + side * 5.65
            let outX = cx + side * 7.25

            addLine(drawn, from: CGPoint(x: outX, y: roofY(atDx: 7.25) - 0.1), to: CGPoint(x: cx - side * 4.1, y: 3.0), progress: pX)
            addLine(drawn, from: CGPoint(x: peakX, y: 18.2), to: CGPoint(x: cx + side * 10.8, y: 11.4), progress: pRoof)
            addLine(drawn, from: CGPoint(x: peakX, y: 18.2), to: CGPoint(x: peakX, y: 3.0), progress: pInner)
            addLine(drawn, from: CGPoint(x: midX, y: roofY(atDx: 5.65)), to: CGPoint(x: midX, y: 5.4), progress: pMid)
            addLine(drawn, from: CGPoint(x: outX, y: roofY(atDx: 7.25)), to: CGPoint(x: outX, y: 1.6), progress: pOuter)
        }

        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 1.8 + holdGlow * 2.8, color: glowColor)
        ctx.setStrokeColor(coreColor)
        ctx.setLineWidth(1.05)
        ctx.setLineCap(.butt)
        ctx.setLineJoin(.miter)
        ctx.addPath(drawn)
        ctx.strokePath()
        ctx.restoreGState()

        let spikes: [(deg: CGFloat, len: CGFloat, start: Double, end: Double)] = [
            (0,   4.1, 0.20, 0.30),
            (-19, 2.9, 0.24, 0.34),
            (19,  2.9, 0.24, 0.34),
            (-38, 2.1, 0.28, 0.38),
            (38,  2.1, 0.28, 0.38)
        ]

        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 2.0 + holdGlow * 3.0, color: glowColor)
        ctx.setFillColor(crownAccent)

        for s in spikes {
            let p = seg(s.start, s.end)
            guard p > 0 else { continue }
            let rad = (90.0 - s.deg) * .pi / 180.0
            let perp = rad + .pi / 2.0
            let baseR = archR + 0.15
            let tipR = baseR + s.len * p * (1.0 + holdGlow * 0.14)
            let halfW: CGFloat = (s.deg == 0) ? 0.52 : 0.44

            let bx = cx + cos(rad) * baseR
            let by = archCenterY + sin(rad) * baseR
            let tx = cx + cos(rad) * tipR
            let ty = archCenterY + sin(rad) * tipR

            let spike = CGMutablePath()
            spike.move(to: CGPoint(x: bx + cos(perp) * halfW, y: by + sin(perp) * halfW))
            spike.addLine(to: CGPoint(x: tx, y: ty))
            spike.addLine(to: CGPoint(x: bx - cos(perp) * halfW, y: by - sin(perp) * halfW))
            spike.closeSubpath()
            ctx.addPath(spike)
            ctx.fillPath()
        }
        ctx.restoreGState()

        if holdGlow > 0.05 {
            ctx.saveGState()
            ctx.setFillColor(glowColor.copy(alpha: holdGlow * 0.26) ?? glowColor)
            let r = 3.6 + holdGlow * 1.8
            ctx.fillEllipse(in: CGRect(x: cx - r, y: archCenterY - r, width: r * 2, height: r * 2))
            ctx.restoreGState()
        }

        ctx.restoreGState()
    }

    func sleepFrame(for kind: CompanionKind) -> NSImage {
        sleepCache[kind] ?? NSImage()
    }

    private func renderFrame(kind: CompanionKind, phase: Double, sleeping: Bool) -> NSImage {
        let ptW: CGFloat
        let ptH: CGFloat
        switch kind {
        case .khn:  ptW = 29; ptH = 20
        case .klek: ptW = 26; ptH = 20
        case .duo:  ptW = 55; ptH = 20
        case .sleepToken: ptW = 24; ptH = 20
        default:    ptW = 24; ptH = 18
        }
        let img = NSImage(size: NSSize(width: ptW, height: ptH), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            NSColor.labelColor.setFill()
            NSColor.labelColor.setStroke()

            switch kind {
            case .khn:
                Self.drawKhn(ctx: ctx, phase: phase, sleeping: sleeping)
            case .klek:
                Self.drawKlek(ctx: ctx, phase: phase, sleeping: sleeping)
            case .duo:
                ctx.saveGState()
                Self.drawKhn(ctx: ctx, phase: phase, sleeping: sleeping)
                ctx.restoreGState()
                ctx.saveGState()
                ctx.translateBy(x: 29.0, y: 0)
                Self.drawKlek(ctx: ctx, phase: phase, sleeping: sleeping)
                ctx.restoreGState()
            case .sleepToken:
                Self.drawSleepTokenSigil(ctx: ctx, phase: phase, palette: .eras[0])
            case .cat:
                Self.drawCat(ctx: ctx, phase: phase, sleeping: sleeping)
            case .dog:
                Self.drawDog(ctx: ctx, phase: phase, sleeping: sleeping)
            case .runner:
                Self.drawRunner(ctx: ctx, phase: phase, sleeping: sleeping)
            case .car:
                Self.drawFastbackCar(ctx: ctx, phase: phase, sleeping: sleeping)
            }
            return true
        }
        img.isTemplate = !kind.isBand
        return img
    }

    // Guitarist fan-art tribute (flared polka-dot cubist hat + horizontal nose + double-neck guitar/bass)
    static func drawKhn(ctx: CGContext, phase: Double, sleeping: Bool) {
        let a = phase * 2.0 * .pi

        let suitBlack = NSColor(red: 0.08, green: 0.08, blue: 0.11, alpha: 1.0).cgColor
        let pureWhite = NSColor(red: 0.96, green: 0.96, blue: 0.98, alpha: 1.0).cgColor
        let sideWhite = NSColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 1.0).cgColor
        let darkOutline = NSColor(red: 0.18, green: 0.19, blue: 0.24, alpha: 0.85).cgColor
        let lightOutline = NSColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 0.55).cgColor
        let goldHair = NSColor(red: 0.86, green: 0.67, blue: 0.22, alpha: 1.0).cgColor
        let neckDark = NSColor(red: 0.16, green: 0.17, blue: 0.21, alpha: 1.0).cgColor

        let beatPhase = (phase * 2.0).truncatingRemainder(dividingBy: 1.0)
        let strumSnap = sleeping ? 0.0 : CGFloat(sin(beatPhase * 2.0 * .pi))
        let headbang = sleeping ? 0.0 : CGFloat(pow(max(0.0, sin(beatPhase * .pi)), 2.2))

        // Black polka-dot torso
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 1.6, y: 0.4))
        body.addLine(to: CGPoint(x: 2.2, y: 6.4))
        body.addQuadCurve(to: CGPoint(x: 9.2, y: 7.4), control: CGPoint(x: 5.5, y: 8.2))
        body.addLine(to: CGPoint(x: 11.2, y: 0.4))
        body.closeSubpath()
        ctx.setFillColor(suitBlack)
        ctx.addPath(body)
        ctx.fillPath()
        ctx.setStrokeColor(lightOutline)
        ctx.setLineWidth(0.5)
        ctx.addPath(body)
        ctx.strokePath()

        ctx.setFillColor(pureWhite)
        for pt in [CGPoint(x: 3.6, y: 5.2), CGPoint(x: 6.0, y: 6.1), CGPoint(x: 4.5, y: 3.0), CGPoint(x: 7.2, y: 3.6), CGPoint(x: 3.2, y: 1.4)] {
            ctx.fillEllipse(in: CGRect(x: pt.x - 0.55, y: pt.y - 0.55, width: 1.1, height: 1.1))
        }

        // Golden hair flowing down back of neck
        let hairSway = sleeping ? 0.0 : CGFloat(sin(a - 0.6)) * 0.9
        ctx.setStrokeColor(goldHair)
        ctx.setLineWidth(1.05)
        ctx.setLineCap(.round)
        for dx in [-1.5, -0.6, 0.3, 1.1] as [CGFloat] {
            let hx = 5.4 + dx
            ctx.move(to: CGPoint(x: hx + 1.0, y: 11.2 - headbang * 0.6))
            ctx.addQuadCurve(
                to: CGPoint(x: hx - 1.5 + hairSway, y: 5.8),
                control: CGPoint(x: hx - 0.6 + hairSway * 0.4, y: 8.4)
            )
            ctx.strokePath()
        }

        // Head + Horizontal Polka-Dot Nose + Flared Cubist Hat
        let headAngle = sleeping ? -0.04 : (CGFloat(sin(a)) * 0.08 - headbang * 0.22)
        let headBobY = sleeping ? 0.0 : (-headbang * 0.95)

        ctx.saveGState()
        ctx.translateBy(x: 8.2, y: 9.8 + headBobY)
        ctx.rotate(by: headAngle)

        let face = CGMutablePath()
        face.addEllipse(in: CGRect(x: -2.0, y: -1.7, width: 4.6, height: 4.2))
        ctx.setFillColor(pureWhite)
        ctx.addPath(face)
        ctx.fillPath()
        ctx.setStrokeColor(darkOutline)
        ctx.setLineWidth(0.45)
        ctx.addPath(face)
        ctx.strokePath()

        ctx.setFillColor(suitBlack)
        ctx.fillEllipse(in: CGRect(x: 0.7, y: 0.6, width: 1.0, height: 1.0))

        let noseWobble = sleeping ? 0.0 : CGFloat(sin(a * 2.0 - 0.7)) * 0.6
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: 1.8, y: 1.2))
        nose.addLine(to: CGPoint(x: 11.2, y: 0.2 + noseWobble))
        nose.addQuadCurve(to: CGPoint(x: 11.2, y: -1.3 + noseWobble), control: CGPoint(x: 12.6, y: -0.55 + noseWobble))
        nose.addLine(to: CGPoint(x: 1.6, y: -0.7))
        nose.closeSubpath()
        ctx.setFillColor(pureWhite)
        ctx.addPath(nose)
        ctx.fillPath()
        ctx.setStrokeColor(darkOutline)
        ctx.setLineWidth(0.45)
        ctx.addPath(nose)
        ctx.strokePath()

        ctx.setFillColor(suitBlack)
        for nx in [3.6, 6.2, 8.8, 10.7] as [CGFloat] {
            let ny = 0.2 - (nx - 2.0) * 0.08 + noseWobble * ((nx - 2.0) / 9.0)
            ctx.fillEllipse(in: CGRect(x: nx - 0.45, y: ny - 0.45, width: 0.9, height: 0.9))
        }

        // Flared 2-facet cubist polka-dot hat
        let leftFacet = CGMutablePath()
        leftFacet.move(to: CGPoint(x: -3.0, y: 1.7))
        leftFacet.addLine(to: CGPoint(x: -4.4, y: 9.2))
        leftFacet.addLine(to: CGPoint(x: 2.0, y: 8.6))
        leftFacet.addLine(to: CGPoint(x: 0.8, y: 1.8))
        leftFacet.closeSubpath()
        ctx.setFillColor(pureWhite)
        ctx.addPath(leftFacet)
        ctx.fillPath()
        ctx.setStrokeColor(darkOutline)
        ctx.setLineWidth(0.45)
        ctx.addPath(leftFacet)
        ctx.strokePath()

        let frontFacet = CGMutablePath()
        frontFacet.move(to: CGPoint(x: 0.8, y: 1.8))
        frontFacet.addLine(to: CGPoint(x: 2.0, y: 8.6))
        frontFacet.addLine(to: CGPoint(x: 5.5, y: 6.4))
        frontFacet.addLine(to: CGPoint(x: 2.6, y: 1.6))
        frontFacet.closeSubpath()
        ctx.setFillColor(sideWhite)
        ctx.addPath(frontFacet)
        ctx.fillPath()
        ctx.setStrokeColor(darkOutline)
        ctx.setLineWidth(0.45)
        ctx.addPath(frontFacet)
        ctx.strokePath()

        ctx.setFillColor(suitBlack)
        let hatDots: [CGPoint] = [
            CGPoint(x: -2.8, y: 7.6), CGPoint(x: -0.6, y: 7.4), CGPoint(x: 0.8, y: 6.5),
            CGPoint(x: -2.4, y: 5.4), CGPoint(x: -0.5, y: 5.1),
            CGPoint(x: -1.8, y: 3.3), CGPoint(x: 0.0, y: 3.2)
        ]
        for d in hatDots {
            ctx.fillEllipse(in: CGRect(x: d.x - 0.45, y: d.y - 0.45, width: 0.9, height: 0.9))
        }

        let hatTri = CGMutablePath()
        hatTri.move(to: CGPoint(x: 3.3, y: 6.3))
        hatTri.addLine(to: CGPoint(x: 1.9, y: 4.3))
        hatTri.addLine(to: CGPoint(x: 3.7, y: 3.9))
        hatTri.closeSubpath()
        ctx.setFillColor(suitBlack)
        ctx.addPath(hatTri)
        ctx.fillPath()

        ctx.restoreGState()

        // Double-neck guitar + bass
        let guitarBounce = sleeping ? 0.0 : CGFloat(sin(a * 2.0)) * 0.4

        ctx.setStrokeColor(neckDark)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 11.2, y: 4.2 + guitarBounce))
        ctx.addLine(to: CGPoint(x: 21.8, y: 8.6 + guitarBounce))
        ctx.strokePath()
        ctx.setStrokeColor(pureWhite)
        ctx.setLineWidth(0.35)
        ctx.move(to: CGPoint(x: 11.4, y: 4.2 + guitarBounce))
        ctx.addLine(to: CGPoint(x: 21.4, y: 8.4 + guitarBounce))
        ctx.strokePath()
        ctx.setFillColor(pureWhite)
        ctx.fillEllipse(in: CGRect(x: 21.2, y: 7.8 + guitarBounce, width: 2.5, height: 1.6))

        ctx.setStrokeColor(neckDark)
        ctx.setLineWidth(1.7)
        ctx.move(to: CGPoint(x: 12.6, y: 2.0 + guitarBounce))
        ctx.addLine(to: CGPoint(x: 25.8, y: 6.4 + guitarBounce))
        ctx.strokePath()
        ctx.setStrokeColor(pureWhite)
        ctx.setLineWidth(0.4)
        ctx.move(to: CGPoint(x: 12.8, y: 2.0 + guitarBounce))
        ctx.addLine(to: CGPoint(x: 25.4, y: 6.2 + guitarBounce))
        ctx.strokePath()
        ctx.setFillColor(pureWhite)
        ctx.fillEllipse(in: CGRect(x: 25.2, y: 5.7 + guitarBounce, width: 2.8, height: 1.7))

        let gBody = CGMutablePath()
        gBody.move(to: CGPoint(x: 6.2, y: 3.6 + guitarBounce))
        gBody.addCurve(to: CGPoint(x: 14.4, y: 4.0 + guitarBounce), control1: CGPoint(x: 8.4, y: 6.2 + guitarBounce), control2: CGPoint(x: 12.6, y: 6.0 + guitarBounce))
        gBody.addCurve(to: CGPoint(x: 15.6, y: 1.2 + guitarBounce), control1: CGPoint(x: 16.2, y: 3.2 + guitarBounce), control2: CGPoint(x: 16.6, y: 1.8 + guitarBounce))
        gBody.addLine(to: CGPoint(x: 7.6, y: 0.4 + guitarBounce))
        gBody.addQuadCurve(to: CGPoint(x: 6.2, y: 3.6 + guitarBounce), control: CGPoint(x: 5.4, y: 1.6 + guitarBounce))
        gBody.closeSubpath()
        ctx.setFillColor(pureWhite)
        ctx.addPath(gBody)
        ctx.fillPath()
        ctx.setStrokeColor(darkOutline)
        ctx.setLineWidth(0.45)
        ctx.addPath(gBody)
        ctx.strokePath()

        ctx.setFillColor(suitBlack)
        for gp in [CGPoint(x: 8.2, y: 3.8), CGPoint(x: 10.6, y: 4.1), CGPoint(x: 9.0, y: 1.8), CGPoint(x: 12.8, y: 2.1)] {
            ctx.fillEllipse(in: CGRect(x: gp.x - 0.5, y: gp.y + guitarBounce - 0.5, width: 1.0, height: 1.0))
        }

        let handY = 3.0 + guitarBounce + strumSnap * 1.4
        ctx.setFillColor(pureWhite)
        ctx.setStrokeColor(darkOutline)
        ctx.setLineWidth(0.45)
        ctx.fillEllipse(in: CGRect(x: 9.8, y: handY - 1.1, width: 2.7, height: 2.2))
        ctx.strokeEllipse(in: CGRect(x: 9.8, y: handY - 1.1, width: 2.7, height: 2.2))

        let fretSlide = sleeping ? 0.0 : CGFloat(sin(a)) * 1.5
        ctx.setFillColor(pureWhite)
        ctx.fillEllipse(in: CGRect(x: 17.5 + fretSlide, y: 6.2 + fretSlide * 0.4 + guitarBounce, width: 2.0, height: 1.8))
    }

    // Drummer fan-art tribute (tall cylindrical polka-dot mask + gold pyramid + gold oval visor + percussive drumsticks)
    static func drawKlek(ctx: CGContext, phase: Double, sleeping: Bool) {
        let a = phase * 2.0 * .pi
        let cx: CGFloat = 13.0

        let maskBlack = NSColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1.0).cgColor
        let suitWhite = NSColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1.0).cgColor
        let maskOutline = NSColor(red: 0.85, green: 0.86, blue: 0.90, alpha: 0.72).cgColor
        let gold = NSColor(red: 0.92, green: 0.76, blue: 0.34, alpha: 1.0).cgColor
        let stickWood = NSColor(red: 0.96, green: 0.88, blue: 0.72, alpha: 1.0).cgColor

        func drumHeight(t: Double) -> (height: CGFloat, impact: CGFloat) {
            let p = t.truncatingRemainder(dividingBy: 1.0)
            let norm = p < 0 ? p + 1.0 : p
            if norm < 0.55 {
                let u = norm / 0.55
                let eased = 0.5 - 0.5 * cos(u * .pi)
                return (CGFloat(eased), 0)
            } else if norm < 0.72 {
                let u = (norm - 0.55) / 0.17
                let drop = 1.0 - (u * u)
                let imp = u > 0.75 ? CGFloat((u - 0.75) / 0.25) : 0
                return (CGFloat(drop), imp)
            } else if norm < 0.86 {
                let u = (norm - 0.72) / 0.14
                let rebound = sin(u * .pi) * 0.26
                let imp = u < 0.35 ? CGFloat(1.0 - u / 0.35) : 0
                return (CGFloat(rebound), imp)
            } else {
                return (0, 0)
            }
        }

        let leftStroke: (height: CGFloat, impact: CGFloat) = sleeping ? (0.1, 0) : drumHeight(t: phase)
        let rightStroke: (height: CGFloat, impact: CGFloat) = sleeping ? (0.15, 0) : drumHeight(t: phase + 0.5)
        let beatHit = max(leftStroke.impact, rightStroke.impact)
        let shoulderDip = sleeping ? 0 : -beatHit * 0.65

        let shoulders = CGMutablePath()
        shoulders.move(to: CGPoint(x: 6.4, y: 0.4))
        shoulders.addLine(to: CGPoint(x: 5.8, y: 4.5 + shoulderDip * 0.5))
        shoulders.addQuadCurve(to: CGPoint(x: 9.8, y: 5.2 + shoulderDip), control: CGPoint(x: 7.4, y: 5.2 + shoulderDip))
        shoulders.addLine(to: CGPoint(x: 16.2, y: 5.2 + shoulderDip))
        shoulders.addQuadCurve(to: CGPoint(x: 20.2, y: 4.5 + shoulderDip * 0.5), control: CGPoint(x: 18.6, y: 5.2 + shoulderDip))
        shoulders.addLine(to: CGPoint(x: 19.6, y: 0.4))
        shoulders.closeSubpath()
        ctx.setFillColor(suitWhite)
        ctx.addPath(shoulders)
        ctx.fillPath()

        ctx.setFillColor(maskBlack)
        for pt in [CGPoint(x: 7.4, y: 3.4), CGPoint(x: 8.6, y: 1.5), CGPoint(x: 18.4, y: 3.4), CGPoint(x: 17.2, y: 1.5)] {
            ctx.fillEllipse(in: CGRect(x: pt.x - 0.65, y: pt.y + shoulderDip * 0.4 - 0.65, width: 1.3, height: 1.3))
        }

        let tri = CGMutablePath()
        tri.move(to: CGPoint(x: cx, y: 3.7 + shoulderDip * 0.5))
        tri.addLine(to: CGPoint(x: cx - 1.9, y: 1.0))
        tri.addLine(to: CGPoint(x: cx + 1.9, y: 1.0))
        tri.closeSubpath()
        ctx.setFillColor(gold)
        ctx.addPath(tri)
        ctx.fillPath()

        let lLift = leftStroke.height
        let rLift = rightStroke.height

        let lHand = CGPoint(x: 4.6, y: 2.4 + lLift * 2.4)
        let lTip = CGPoint(x: 1.2 + lLift * 3.2, y: 4.4 + lLift * 10.2)
        ctx.setStrokeColor(stickWood)
        ctx.setLineWidth(1.4)
        ctx.setLineCap(.round)
        ctx.move(to: lHand); ctx.addLine(to: lTip); ctx.strokePath()
        ctx.setFillColor(stickWood)
        ctx.fillEllipse(in: CGRect(x: lTip.x - 0.95, y: lTip.y - 0.95, width: 1.9, height: 1.9))
        if leftStroke.impact > 0.25 {
            ctx.setStrokeColor(gold)
            ctx.setLineWidth(0.85)
            ctx.move(to: CGPoint(x: lTip.x - 1.2, y: lTip.y - 1.4))
            ctx.addLine(to: CGPoint(x: lTip.x + 1.4, y: lTip.y - 1.4))
            ctx.strokePath()
        }
        ctx.setFillColor(maskBlack)
        ctx.setStrokeColor(maskOutline)
        ctx.setLineWidth(0.5)
        ctx.fillEllipse(in: CGRect(x: lHand.x - 1.3, y: lHand.y - 1.2, width: 2.6, height: 2.4))
        ctx.strokeEllipse(in: CGRect(x: lHand.x - 1.3, y: lHand.y - 1.2, width: 2.6, height: 2.4))

        let rHand = CGPoint(x: 21.4, y: 2.6 + rLift * 2.8)
        let rTip = CGPoint(x: 24.8 - rLift * 4.4, y: 4.6 + rLift * 10.6)
        ctx.setStrokeColor(stickWood)
        ctx.setLineWidth(1.4)
        ctx.move(to: rHand); ctx.addLine(to: rTip); ctx.strokePath()
        ctx.setFillColor(stickWood)
        ctx.fillEllipse(in: CGRect(x: rTip.x - 0.95, y: rTip.y - 0.95, width: 1.9, height: 1.9))
        if rightStroke.impact > 0.25 {
            ctx.setStrokeColor(gold)
            ctx.setLineWidth(0.85)
            ctx.move(to: CGPoint(x: rTip.x - 1.4, y: rTip.y - 1.4))
            ctx.addLine(to: CGPoint(x: rTip.x + 1.2, y: rTip.y - 1.4))
            ctx.strokePath()
        }
        ctx.setFillColor(maskBlack)
        ctx.setStrokeColor(maskOutline)
        ctx.setLineWidth(0.5)
        ctx.fillEllipse(in: CGRect(x: rHand.x - 1.3, y: rHand.y - 1.2, width: 2.6, height: 2.4))
        ctx.strokeEllipse(in: CGRect(x: rHand.x - 1.3, y: rHand.y - 1.2, width: 2.6, height: 2.4))

        let tilt = sleeping ? 0.04 : CGFloat(sin(a)) * 0.24
        let bobY = sleeping ? -0.3 : (CGFloat(sin(a * 2.0 + 0.6)) * 0.55 - beatHit * 1.1)

        ctx.saveGState()
        ctx.translateBy(x: cx, y: 4.6 + bobY)
        ctx.rotate(by: tilt)

        let maskPath = CGMutablePath()
        maskPath.move(to: CGPoint(x: -3.5, y: 0.0))
        maskPath.addLine(to: CGPoint(x: -3.5, y: 9.2))
        maskPath.addArc(center: CGPoint(x: 0, y: 9.2), radius: 3.5, startAngle: .pi, endAngle: 0, clockwise: true)
        maskPath.addLine(to: CGPoint(x: 3.5, y: 0.0))
        maskPath.closeSubpath()

        ctx.setFillColor(maskBlack)
        ctx.addPath(maskPath)
        ctx.fillPath()
        ctx.setStrokeColor(maskOutline)
        ctx.setLineWidth(0.65)
        ctx.addPath(maskPath)
        ctx.strokePath()

        ctx.setFillColor(suitWhite)
        let dots: [CGPoint] = [
            CGPoint(x: -1.7, y: 11.1), CGPoint(x: 1.6, y: 11.1),
            CGPoint(x: 0.0, y: 10.0),
            CGPoint(x: -2.4, y: 7.4), CGPoint(x: 2.4, y: 7.4),
            CGPoint(x: -2.1, y: 5.2), CGPoint(x: 2.1, y: 5.2)
        ]
        for d in dots {
            ctx.fillEllipse(in: CGRect(x: d.x - 0.55, y: d.y - 0.55, width: 1.1, height: 1.1))
        }

        let pyramid = CGMutablePath()
        pyramid.move(to: CGPoint(x: 0, y: 15.0))
        pyramid.addLine(to: CGPoint(x: -1.5, y: 12.5))
        pyramid.addLine(to: CGPoint(x: 1.5, y: 12.5))
        pyramid.closeSubpath()
        ctx.setFillColor(gold)
        ctx.addPath(pyramid)
        ctx.fillPath()

        func drawDiamond(x: CGFloat, y: CGFloat) {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x, y: y + 1.0))
            p.addLine(to: CGPoint(x: x + 0.85, y: y))
            p.addLine(to: CGPoint(x: x, y: y - 1.0))
            p.addLine(to: CGPoint(x: x - 0.85, y: y))
            p.closeSubpath()
            ctx.setFillColor(gold)
            ctx.addPath(p)
            ctx.fillPath()
        }
        drawDiamond(x: -1.8, y: 9.0)
        drawDiamond(x: 1.8, y: 9.0)

        let noseSway = sleeping ? 0 : CGFloat(sin(a - 0.5)) * 0.55
        ctx.setStrokeColor(NSColor(red: 0.80, green: 0.82, blue: 0.88, alpha: 0.88).cgColor)
        ctx.setLineWidth(1.35)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 0, y: 8.7))
        ctx.addLine(to: CGPoint(x: noseSway, y: 4.8))
        ctx.strokePath()

        let visorRect = CGRect(x: -2.4, y: 1.6, width: 4.8, height: 2.3)
        let visorPath = CGPath(roundedRect: visorRect, cornerWidth: 1.15, cornerHeight: 1.15, transform: nil)
        ctx.setFillColor(maskBlack)
        ctx.addPath(visorPath)
        ctx.fillPath()
        ctx.setStrokeColor(gold)
        ctx.setLineWidth(0.95)
        ctx.addPath(visorPath)
        ctx.strokePath()

        if !sleeping {
            ctx.setFillColor(suitWhite)
            ctx.fillEllipse(in: CGRect(x: -1.35, y: 2.4, width: 0.85, height: 0.75))
            ctx.fillEllipse(in: CGRect(x: 0.5, y: 2.4, width: 0.85, height: 0.75))
        }

        ctx.restoreGState()
    }

    // Running / Sleeping Cat Silhouette
    private static func drawCat(ctx: CGContext, phase: Double, sleeping: Bool) {
        if sleeping {
            let body = CGMutablePath()
            body.addEllipse(in: CGRect(x: 4, y: 2.5, width: 13.5, height: 8.5))
            ctx.addPath(body); ctx.fillPath()
            ctx.fillEllipse(in: CGRect(x: 12.5, y: 5.5, width: 6.2, height: 5.8))
            let ears = CGMutablePath()
            ears.move(to: CGPoint(x: 13.4, y: 10.2)); ears.addLine(to: CGPoint(x: 14.3, y: 13.4)); ears.addLine(to: CGPoint(x: 15.8, y: 10.8))
            ears.move(to: CGPoint(x: 16.0, y: 10.8)); ears.addLine(to: CGPoint(x: 17.5, y: 13.3)); ears.addLine(to: CGPoint(x: 18.2, y: 10.2))
            ctx.addPath(ears); ctx.fillPath()
            ctx.setLineWidth(1.0); ctx.setLineCap(.round); ctx.setLineJoin(.round)
            let zPath = CGMutablePath()
            zPath.move(to: CGPoint(x: 19.2, y: 15.2)); zPath.addLine(to: CGPoint(x: 22.0, y: 15.2))
            zPath.addLine(to: CGPoint(x: 19.2, y: 12.6)); zPath.addLine(to: CGPoint(x: 22.0, y: 12.6))
            ctx.addPath(zPath); ctx.strokePath()
            return
        }

        let a = phase * 2.0 * .pi
        let bounce = CGFloat(sin(a * 2.0)) * 0.9
        let strideF = CGFloat(sin(a)) * 3.4
        let strideB = CGFloat(sin(a + .pi * 0.85)) * 3.4
        let tailWave = CGFloat(cos(a)) * 2.1

        let torso = CGMutablePath()
        torso.move(to: CGPoint(x: 6.5, y: 7.5 + bounce))
        torso.addCurve(to: CGPoint(x: 16.2, y: 8.6 + bounce), control1: CGPoint(x: 9.5, y: 10.6 + bounce), control2: CGPoint(x: 13.5, y: 10.5 + bounce))
        torso.addCurve(to: CGPoint(x: 6.5, y: 7.5 + bounce), control1: CGPoint(x: 13.5, y: 5.5 + bounce), control2: CGPoint(x: 9.2, y: 5.2 + bounce))
        ctx.addPath(torso); ctx.fillPath()
        ctx.fillEllipse(in: CGRect(x: 15.2, y: 8.2 + bounce, width: 5.2, height: 4.8))

        let ears = CGMutablePath()
        ears.move(to: CGPoint(x: 15.9, y: 12.2 + bounce)); ears.addLine(to: CGPoint(x: 16.6, y: 15.4 + bounce)); ears.addLine(to: CGPoint(x: 18.0, y: 12.6 + bounce))
        ears.move(to: CGPoint(x: 18.0, y: 12.6 + bounce)); ears.addLine(to: CGPoint(x: 19.3, y: 15.2 + bounce)); ears.addLine(to: CGPoint(x: 20.0, y: 12.0 + bounce))
        ctx.addPath(ears); ctx.fillPath()

        ctx.setLineWidth(1.7); ctx.setLineCap(.round)
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: 6.8, y: 8.2 + bounce))
        tail.addQuadCurve(to: CGPoint(x: 2.0, y: 12.2 + tailWave), control: CGPoint(x: 3.2, y: 7.8 + bounce))
        ctx.addPath(tail); ctx.strokePath()

        ctx.setLineWidth(1.75)
        let legs = CGMutablePath()
        legs.move(to: CGPoint(x: 15.2, y: 7.4 + bounce)); legs.addLine(to: CGPoint(x: 15.5 + strideF, y: 2.4 + max(0, -strideF * 0.35)))
        legs.move(to: CGPoint(x: 14.0, y: 7.2 + bounce)); legs.addLine(to: CGPoint(x: 14.0 - strideF * 0.85, y: 2.6 + max(0, strideF * 0.3)))
        legs.move(to: CGPoint(x: 8.2, y: 7.0 + bounce)); legs.addLine(to: CGPoint(x: 7.6 + strideB, y: 2.4 + max(0, -strideB * 0.35)))
        legs.move(to: CGPoint(x: 7.2, y: 7.0 + bounce)); legs.addLine(to: CGPoint(x: 6.8 - strideB * 0.85, y: 2.6 + max(0, strideB * 0.3)))
        ctx.addPath(legs); ctx.strokePath()
    }

    // Bounding Dog Silhouette
    private static func drawDog(ctx: CGContext, phase: Double, sleeping: Bool) {
        let a = phase * 2.0 * .pi
        let bounce = sleeping ? 0 : CGFloat(sin(a * 2.0)) * 1.1
        let strideF = sleeping ? 0 : CGFloat(sin(a)) * 3.6
        let strideB = sleeping ? 0 : CGFloat(sin(a + .pi * 0.75)) * 3.6

        let body = CGPath(roundedRect: CGRect(x: 5.5, y: 6.2 + bounce, width: 10.8, height: 5.0), cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
        ctx.addPath(body); ctx.fillPath()
        ctx.fillEllipse(in: CGRect(x: 14.8, y: 8.6 + bounce, width: 5.0, height: 4.6))
        let snout = CGPath(roundedRect: CGRect(x: 18.2, y: 9.0 + bounce, width: 3.6, height: 2.5), cornerWidth: 1.1, cornerHeight: 1.1, transform: nil)
        ctx.addPath(snout); ctx.fillPath()

        let earAngle = sleeping ? 0 : CGFloat(cos(a)) * 0.9
        let ear = CGPath(roundedRect: CGRect(x: 14.8 - earAngle, y: 8.0 + bounce, width: 2.1, height: 4.0), cornerWidth: 1.0, cornerHeight: 1.0, transform: nil)
        ctx.addPath(ear); ctx.fillPath()

        ctx.setLineWidth(1.8); ctx.setLineCap(.round)
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: 6.0, y: 10.2 + bounce))
        tail.addLine(to: CGPoint(x: 2.8, y: 13.2 + (sleeping ? 0 : CGFloat(sin(a * 2)) * 1.8)))
        ctx.addPath(tail); ctx.strokePath()

        ctx.setLineWidth(2.0)
        let legs = CGMutablePath()
        legs.move(to: CGPoint(x: 14.8, y: 7.0 + bounce)); legs.addLine(to: CGPoint(x: 15.2 + strideF, y: 2.2))
        legs.move(to: CGPoint(x: 13.4, y: 7.0 + bounce)); legs.addLine(to: CGPoint(x: 13.2 - strideF * 0.8, y: 2.4))
        legs.move(to: CGPoint(x: 7.5, y: 6.8 + bounce)); legs.addLine(to: CGPoint(x: 7.0 + strideB, y: 2.2))
        legs.move(to: CGPoint(x: 6.4, y: 6.8 + bounce)); legs.addLine(to: CGPoint(x: 6.0 - strideB * 0.8, y: 2.4))
        ctx.addPath(legs); ctx.strokePath()
    }

    // Minimalist Sprinter
    private static func drawRunner(ctx: CGContext, phase: Double, sleeping: Bool) {
        let a = phase * 2.0 * .pi
        let bounce = sleeping ? 0 : CGFloat(abs(sin(a))) * 1.1
        let legA = sleeping ? 0.15 : CGFloat(sin(a)) * 4.4
        let legB = sleeping ? -0.15 : CGFloat(sin(a + .pi)) * 4.4
        let armA = sleeping ? -0.2 : CGFloat(sin(a + .pi)) * 3.4
        let armB = sleeping ? 0.2 : CGFloat(sin(a)) * 3.4

        ctx.fillEllipse(in: CGRect(x: 11.4, y: 12.6 + bounce, width: 3.4, height: 3.4))
        ctx.setLineWidth(2.0); ctx.setLineCap(.round); ctx.setLineJoin(.round)

        let hip = CGPoint(x: 10.6, y: 7.2 + bounce)
        let shoulder = CGPoint(x: 12.6, y: 11.8 + bounce)
        ctx.move(to: hip); ctx.addLine(to: shoulder); ctx.strokePath()

        ctx.setLineWidth(1.9)
        let legs = CGMutablePath()
        legs.move(to: hip)
        legs.addLine(to: CGPoint(x: hip.x + legA * 0.65 + 0.6, y: 4.5 + bounce + max(0, legA * 0.25)))
        legs.addLine(to: CGPoint(x: hip.x + legA, y: 2.0 + max(0, -legA * 0.3)))
        legs.move(to: hip)
        legs.addLine(to: CGPoint(x: hip.x + legB * 0.65 + 0.6, y: 4.5 + bounce + max(0, legB * 0.25)))
        legs.addLine(to: CGPoint(x: hip.x + legB, y: 2.0 + max(0, -legB * 0.3)))
        ctx.addPath(legs); ctx.strokePath()

        ctx.setLineWidth(1.6)
        ctx.move(to: shoulder); ctx.addLine(to: CGPoint(x: shoulder.x + armA, y: 9.2 + bounce + armA * 0.25))
        ctx.move(to: shoulder); ctx.addLine(to: CGPoint(x: shoulder.x + armB, y: 9.2 + bounce + armB * 0.25))
        ctx.strokePath()
    }

    // Minimalist Fastback Silhouette + Animated Speed Lines
    private static func drawFastbackCar(ctx: CGContext, phase: Double, sleeping: Bool) {
        let bounce = sleeping ? 0 : CGFloat(sin(phase * 4.0 * .pi)) * 0.45
        let ox: CGFloat = sleeping ? 1.5 : 3.2

        if !sleeping {
            ctx.setLineWidth(1.1); ctx.setLineCap(.round)
            let p1 = CGFloat((phase * 2.0).truncatingRemainder(dividingBy: 1.0))
            let p2 = CGFloat(((phase * 2.0) + 0.5).truncatingRemainder(dividingBy: 1.0))
            ctx.move(to: CGPoint(x: 0.8 + p1 * 1.4, y: 10.6)); ctx.addLine(to: CGPoint(x: 3.4 + p1 * 1.0, y: 10.6))
            ctx.move(to: CGPoint(x: 0.4 + p2 * 1.2, y: 7.4)); ctx.addLine(to: CGPoint(x: 2.8 + p2 * 1.0, y: 7.4))
            ctx.strokePath()
        }

        let car = CGMutablePath()
        car.move(to: CGPoint(x: ox + 0.6, y: 5.4 + bounce))
        car.addLine(to: CGPoint(x: ox + 0.6, y: 8.6 + bounce))
        car.addCurve(to: CGPoint(x: ox + 6.4, y: 13.0 + bounce), control1: CGPoint(x: ox + 1.6, y: 11.4 + bounce), control2: CGPoint(x: ox + 4.0, y: 13.0 + bounce))
        car.addCurve(to: CGPoint(x: ox + 13.4, y: 10.2 + bounce), control1: CGPoint(x: ox + 9.4, y: 13.0 + bounce), control2: CGPoint(x: ox + 11.8, y: 11.6 + bounce))
        car.addCurve(to: CGPoint(x: ox + 19.2, y: 7.2 + bounce), control1: CGPoint(x: ox + 16.4, y: 9.6 + bounce), control2: CGPoint(x: ox + 18.8, y: 8.8 + bounce))
        car.addLine(to: CGPoint(x: ox + 19.2, y: 5.4 + bounce))
        car.closeSubpath()
        ctx.addPath(car); ctx.fillPath()

        ctx.setBlendMode(.clear)
        ctx.fillEllipse(in: CGRect(x: ox + 2.2, y: 2.6 + bounce, width: 4.6, height: 4.6))
        ctx.fillEllipse(in: CGRect(x: ox + 13.0, y: 2.6 + bounce, width: 4.6, height: 4.6))
        ctx.setBlendMode(.normal)

        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: ox + 3.0, y: 3.3 + bounce, width: 3.1, height: 3.1))
        ctx.strokeEllipse(in: CGRect(x: ox + 13.8, y: 3.3 + bounce, width: 3.1, height: 3.1))
    }
}

// MARK: - Native System Telemetry Sampler

final class SystemSampler {
    private var prevUser: UInt32 = 0
    private var prevSys: UInt32 = 0
    private var prevIdle: UInt32 = 0
    private var prevNice: UInt32 = 0
    private var hasPrev = false

    let chipName: String = {
        var size: Int = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        if size > 0 {
            var buf = [CChar](repeating: 0, count: size)
            if sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0) == 0 {
                let raw = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
                if !raw.isEmpty {
                    // Compact long Intel strings while keeping "Apple M1 Pro", "Apple M5", etc. intact
                    return raw.replacingOccurrences(of: "(R)", with: "")
                              .replacingOccurrences(of: "(TM)", with: "")
                              .components(separatedBy: " @").first ?? raw
                }
            }
        }
        return "macOS"
    }()

    func sampleCPU() -> Double {
        var cpuInfo = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &cpuInfo) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        let user = cpuInfo.cpu_ticks.0
        let sys = cpuInfo.cpu_ticks.1
        let idle = cpuInfo.cpu_ticks.2
        let nice = cpuInfo.cpu_ticks.3

        defer {
            prevUser = user; prevSys = sys; prevIdle = idle; prevNice = nice
            hasPrev = true
        }
        guard hasPrev else { return 8.0 }

        let dUser = Double(user &- prevUser)
        let dSys = Double(sys &- prevSys)
        let dIdle = Double(idle &- prevIdle)
        let dNice = Double(nice &- prevNice)
        let total = dUser + dSys + dIdle + dNice
        guard total > 0 else { return 0 }
        return min(100.0, max(0.0, ((dUser + dSys + dNice) / total) * 100.0))
    }

    func sampleMemory() -> (usedGB: Double, totalGB: Double, usedPercent: Double) {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let totalGB = totalBytes / 1_073_741_824.0

        var vmStat = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vmStat) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, totalGB, 0) }

        let pageSize = Double(vm_kernel_page_size)
        let active = Double(vmStat.active_count) * pageSize
        let wired = Double(vmStat.wire_count) * pageSize
        let compressed = Double(vmStat.compressor_page_count) * pageSize
        let usedBytes = active + wired + compressed
        let usedGB = usedBytes / 1_073_741_824.0
        let pct = min(100.0, max(0.0, (usedBytes / totalBytes) * 100.0))
        return (usedGB, totalGB, pct)
    }

    func sampleSwapMB() -> Double {
        var xsw = xsw_usage()
        var size = MemoryLayout<xsw_usage>.stride
        let rc = sysctlbyname("vm.swapusage", &xsw, &size, nil, 0)
        guard rc == 0 else { return 0 }
        return Double(xsw.xsu_used) / 1_048_576.0
    }

    func sampleLoadAvg() -> Double {
        var loads = [Double](repeating: 0, count: 3)
        getloadavg(&loads, 3)
        return loads[0]
    }

    func sampleBatteryPercent() -> Int? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for ps in list {
            if let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
               let cap = desc[kIOPSCurrentCapacityKey] as? Int {
                return cap
            }
        }
        return nil
    }

    func sampleTopProcesses(sortBy: TopSortMode) -> [ProcessEntry] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-Ao", "pid,pcpu,rss,comm", sortBy == .cpu ? "-r" : "-m"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }

        var list: [ProcessEntry] = []
        let lines = text.split(separator: "\n").dropFirst()
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int(parts[0]) else { continue }
            let cpuStr = String(parts[1]).replacingOccurrences(of: ",", with: ".")
            let cpu = Double(cpuStr) ?? 0
            let rssKB = Double(parts[2]) ?? 0
            let shortName = Self.cleanProcessName(String(parts[3]))
            if shortName == "ps" { continue }
            list.append(ProcessEntry(id: pid, pid: pid, name: shortName, cpuPercent: cpu, memoryMB: rssKB / 1024.0))
            if list.count >= 5 { break }
        }
        return list
    }

    private static func cleanProcessName(_ path: String) -> String {
        if let appRange = path.range(of: ".app/") {
            let prefix = String(path[..<appRange.lowerBound])
            if let lastSlash = prefix.lastIndex(of: "/") {
                let appName = String(prefix[prefix.index(after: lastSlash)...])
                if !appName.isEmpty { return appName }
            }
        }
        return (path as NSString).lastPathComponent
    }
}

// MARK: - Store

final class PulseStore: ObservableObject {
    @Published var cpuPercent: Double = 0
    @Published var cpuHistory: [Double] = Array(repeating: 0, count: 28)
    @Published var memUsedGB: Double = 0
    @Published var memTotalGB: Double = 16
    @Published var memPercent: Double = 0
    @Published var swapMB: Double = 0
    @Published var loadAvg: Double = 0
    @Published var batteryPercent: Int?
    @Published var chipName: String = "macOS"
    @Published var topProcesses: [ProcessEntry] = []
    @Published var topSortMode: TopSortMode = .cpu {
        didSet { refreshTopProcessesAsync() }
    }
    @Published var companion: CompanionKind {
        didSet {
            UserDefaults.standard.set(companion.rawValue, forKey: companionPrefKey)
            onVisualSettingsChanged?()
        }
    }
    @Published var showPercentInBar: Bool {
        didSet {
            UserDefaults.standard.set(showPercentInBar, forKey: showPercentPrefKey)
            onVisualSettingsChanged?()
        }
    }
    @Published var paceProfile: PaceProfile {
        didSet {
            UserDefaults.standard.set(paceProfile.rawValue, forKey: paceProfilePrefKey)
            onVisualSettingsChanged?()
        }
    }
    @Published var launchAtLogin: Bool = false
    @Published var isPopoverOpen: Bool = false

    var onVisualSettingsChanged: (() -> Void)?

    private let sampler = SystemSampler()
    private var sampleTimer: Timer?

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    init() {
        let savedKind = UserDefaults.standard.string(forKey: companionPrefKey) ?? CompanionKind.duo.rawValue
        self.companion = CompanionKind(rawValue: savedKind) ?? .duo
        self.showPercentInBar = UserDefaults.standard.bool(forKey: showPercentPrefKey)
        let savedPace = UserDefaults.standard.string(forKey: paceProfilePrefKey) ?? PaceProfile.normal.rawValue
        self.paceProfile = PaceProfile(rawValue: savedPace) ?? .normal
        self.launchAtLogin = FileManager.default.fileExists(atPath: launchAgentURL.path)
        self.chipName = sampler.chipName

        sampleNow()
        sampleTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.sampleNow()
        }
    }

    deinit {
        sampleTimer?.invalidate()
    }

    func sampleNow() {
        let cpu = sampler.sampleCPU()
        cpuPercent = cpu
        cpuHistory.append(cpu)
        if cpuHistory.count > 28 {
            cpuHistory.removeFirst(cpuHistory.count - 28)
        }

        if isPopoverOpen {
            let mem = sampler.sampleMemory()
            memUsedGB = mem.usedGB
            memTotalGB = mem.totalGB
            memPercent = mem.usedPercent
            swapMB = sampler.sampleSwapMB()
            loadAvg = sampler.sampleLoadAvg()
            batteryPercent = sampler.sampleBatteryPercent()
            refreshTopProcessesAsync()
        }

        onVisualSettingsChanged?()
    }

    func refreshAllForPopover() {
        isPopoverOpen = true
        launchAtLogin = FileManager.default.fileExists(atPath: launchAgentURL.path)
        let mem = sampler.sampleMemory()
        memUsedGB = mem.usedGB
        memTotalGB = mem.totalGB
        memPercent = mem.usedPercent
        swapMB = sampler.sampleSwapMB()
        loadAvg = sampler.sampleLoadAvg()
        batteryPercent = sampler.sampleBatteryPercent()
        refreshTopProcessesAsync()
    }

    func refreshTopProcessesAsync() {
        let mode = topSortMode
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            let procs = self.sampler.sampleTopProcesses(sortBy: mode)
            DispatchQueue.main.async {
                self.topProcesses = procs
            }
        }
    }

    func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func toggleLaunchAtLogin() {
        let fm = FileManager.default
        if launchAtLogin {
            try? fm.removeItem(at: launchAgentURL)
            launchAtLogin = false
        } else {
            let dir = launchAgentURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": launchAgentLabel,
                "ProgramArguments": ["/usr/bin/open", "-a", appBundlePath],
                "RunAtLoad": true
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentURL, options: .atomic)
                launchAtLogin = true
            }
        }
    }

    var paceLabel: String {
        switch companion {
        case .sleepToken:
            if cpuPercent < 3.5 { return "Worship · Silence" }
            if cpuPercent < 18 { return "Alkaline · Calm pulse" }
            if cpuPercent < 45 { return "The Summoning · Rising" }
            if cpuPercent < 75 { return "Vore · Breakdown!" }
            return "Take Me Back To Eden!"
        case .khn:
            if cpuPercent < 3.5 { return "Microtonal tuning" }
            if cpuPercent < 18 { return "Hypnotic loop (4/4)" }
            if cpuPercent < 45 { return "Math-rock 7/8" }
            if cpuPercent < 75 { return "Double-neck on fire!" }
            return "Full KEXP Trans Musicales!"
        case .klek:
            if cpuPercent < 3.5 { return "Between tracks" }
            if cpuPercent < 18 { return "Chill groove (4/4)" }
            if cpuPercent < 45 { return "Math-rock 7/8" }
            if cpuPercent < 75 { return "Drum solo!" }
            return "Full KEXP Trans Musicales!"
        case .duo:
            if cpuPercent < 3.5 { return "Soundcheck" }
            if cpuPercent < 18 { return "Live Groove (4/4)" }
            if cpuPercent < 45 { return "Live Math-rock 7/8" }
            if cpuPercent < 75 { return "Peak Live Set!" }
            return "Full KEXP Trans Musicales!"
        default:
            if cpuPercent < 3.5 { return "Idle (napping)" }
            if cpuPercent < 18 { return "Calm trot" }
            if cpuPercent < 45 { return "Brisk run" }
            if cpuPercent < 75 { return "Fast sprint" }
            return "Full turbo!"
        }
    }
}

// MARK: - SwiftUI Popover View

struct PulsePopoverView: View {
    @ObservedObject var store: PulseStore

    var body: some View {
        VStack(spacing: 13) {
            headerView
            sparklineCard
            telemetryStrip
            companionSelector
            topProcessesSection

            Rectangle()
                .fill(CockpitTheme.border)
                .frame(height: 0.75)

            footerView
        }
        .padding(16)
        .frame(width: 344)
        .fixedSize(horizontal: true, vertical: true)
        .background(CockpitTheme.bg)
        .preferredColorScheme(.dark)
    }

    private var headerView: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(cpuStatusColor)
                        .frame(width: 6.5, height: 6.5)
                    Text("PULSE RUN")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(CockpitTheme.inkPrimary)
                        .tracking(1.1)
                }
                Text("\(store.companion == .duo ? "Duo Live" : store.companion.rawValue) · \(store.paceLabel)")
                    .font(.system(size: 11))
                    .foregroundColor(CockpitTheme.inkSecondary)
            }

            Spacer()

            Text(String(format: "%.0f%%", store.cpuPercent))
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(cpuStatusColor)
        }
    }

    private var cpuStatusColor: Color {
        if store.cpuPercent >= 70 { return CockpitTheme.accentRed }
        if store.cpuPercent >= 35 { return CockpitTheme.accentAmber }
        return CockpitTheme.inkPrimary
    }

    private var sparklineCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("CPU ACTIVITY")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(CockpitTheme.inkSecondary)
                    .tracking(1.2)
                Spacer()
                Text(String(format: "Load %.2f", store.loadAvg))
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundColor(CockpitTheme.inkSecondary)
            }

            GeometryReader { geo in
                let values = store.cpuHistory
                let w = geo.size.width
                let h = geo.size.height
                let stepX = values.count > 1 ? w / CGFloat(values.count - 1) : w

                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h * 0.5))
                        p.addLine(to: CGPoint(x: w, y: h * 0.5))
                    }
                    .stroke(Color.white.opacity(0.06), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))

                    Path { p in
                        guard !values.isEmpty else { return }
                        p.move(to: CGPoint(x: 0, y: h))
                        for (i, val) in values.enumerated() {
                            let x = CGFloat(i) * stepX
                            let y = h - (CGFloat(min(100, max(2, val))) / 100.0) * h
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                        p.addLine(to: CGPoint(x: w, y: h))
                        p.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [
                                (store.cpuPercent >= 65 ? CockpitTheme.accentRed : CockpitTheme.inkPrimary).opacity(0.22),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { p in
                        guard !values.isEmpty else { return }
                        for (i, val) in values.enumerated() {
                            let x = CGFloat(i) * stepX
                            let y = h - (CGFloat(min(100, max(2, val))) / 100.0) * h
                            if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                            else { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(
                        store.cpuPercent >= 65 ? CockpitTheme.accentRed : CockpitTheme.inkPrimary,
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                    )
                }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(CockpitTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(CockpitTheme.border, lineWidth: 0.75)
                )
        )
    }

    private var telemetryStrip: some View {
        HStack(spacing: 7) {
            metricTile(
                label: "RAM",
                value: String(format: "%.1f GB", store.memUsedGB),
                sub: String(format: "%.0f%% / %.0f", store.memPercent, store.memTotalGB)
            )
            metricTile(
                label: "SWAP",
                value: store.swapMB >= 1024
                    ? String(format: "%.1f GB", store.swapMB / 1024.0)
                    : String(format: "%.0f MB", store.swapMB),
                sub: store.swapMB > 4096 ? "High" : "Healthy"
            )
            metricTile(
                label: "BATTERY",
                value: store.batteryPercent.map { "\($0)%" } ?? "AC Power",
                sub: store.chipName
            )
        }
    }

    private func metricTile(label: String, value: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 8.8, weight: .semibold))
                .foregroundColor(CockpitTheme.inkSecondary)
                .tracking(1.0)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(CockpitTheme.inkPrimary)
            Text(sub)
                .font(.system(size: 9.5))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundColor(CockpitTheme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(CockpitTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(CockpitTheme.border, lineWidth: 0.75)
                )
        )
    }

    private var companionSelector: some View {
        let bandKinds: [CompanionKind] = [.khn, .klek, .duo, .sleepToken]
        let classicKinds: [CompanionKind] = [.cat, .dog, .runner, .car]

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("COMPANION")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(CockpitTheme.inkSecondary)
                    .tracking(1.2)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(PaceProfile.allCases) { profile in
                        pacePill(profile)
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(CockpitTheme.surface)
                )
            }
            .padding(.horizontal, 2)

            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(bandKinds) { kind in
                        companionPill(kind, accent: kind == .duo)
                    }
                }
                HStack(spacing: 4) {
                    ForEach(classicKinds) { kind in
                        companionPill(kind, accent: false)
                    }
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(CockpitTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(CockpitTheme.border, lineWidth: 0.75)
                    )
            )
        }
    }

    private func pacePill(_ profile: PaceProfile) -> some View {
        let active = store.paceProfile == profile
        return Button {
            store.paceProfile = profile
        } label: {
            Text(profile.rawValue)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(active ? CockpitTheme.bg : CockpitTheme.inkSecondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(active ? CockpitTheme.inkPrimary : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func companionPill(_ kind: CompanionKind, accent: Bool) -> some View {
        let active = store.companion == kind
        return Button {
            store.companion = kind
        } label: {
            Text(kind == .duo ? "Duo Live" : (kind == .sleepToken ? "Sigil ST" : kind.rawValue))
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundColor(active ? (accent ? .white : CockpitTheme.bg) : CockpitTheme.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(active ? (accent ? CockpitTheme.accentRed : CockpitTheme.inkPrimary) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private var topProcessesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("TOP 5 PROCESSES")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(CockpitTheme.inkSecondary)
                    .tracking(1.2)
                Spacer()
                HStack(spacing: 2) {
                    sortPill(.cpu)
                    sortPill(.ram)
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(CockpitTheme.surface)
                )
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                if store.topProcesses.isEmpty {
                    Text("Sampling…")
                        .font(.system(size: 11))
                        .foregroundColor(CockpitTheme.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                } else {
                    ForEach(Array(store.topProcesses.enumerated()), id: \.element.id) { idx, proc in
                        if idx > 0 {
                            Rectangle()
                                .fill(Color.white.opacity(0.05))
                                .frame(height: 0.5)
                                .padding(.horizontal, 10)
                        }
                        HStack(spacing: 8) {
                            Text(proc.name)
                                .font(.system(size: 11.2))
                                .foregroundColor(CockpitTheme.inkPrimary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text(String(format: "%.1f%%", proc.cpuPercent))
                                .font(.system(size: 10.5, weight: store.topSortMode == .cpu ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundColor(proc.cpuPercent >= 50 ? CockpitTheme.accentRed : (store.topSortMode == .cpu ? CockpitTheme.inkPrimary : CockpitTheme.inkSecondary))
                                .frame(width: 44, alignment: .trailing)
                            Text(proc.memoryMB >= 1024
                                 ? String(format: "%.1f GB", proc.memoryMB / 1024.0)
                                 : String(format: "%.0f MB", proc.memoryMB))
                                .font(.system(size: 10.5, weight: store.topSortMode == .ram ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundColor(proc.memoryMB >= 1024 ? CockpitTheme.accentAmber : (store.topSortMode == .ram ? CockpitTheme.inkPrimary : CockpitTheme.inkSecondary))
                                .frame(width: 52, alignment: .trailing)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(CockpitTheme.inset)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(CockpitTheme.border, lineWidth: 0.75)
                    )
            )
        }
    }

    private func sortPill(_ mode: TopSortMode) -> some View {
        let active = store.topSortMode == mode
        return Button {
            store.topSortMode = mode
        } label: {
            Text(mode.rawValue)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(active ? CockpitTheme.bg : CockpitTheme.inkSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(active ? CockpitTheme.inkPrimary : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private var footerView: some View {
        HStack(spacing: 8) {
            Button {
                store.showPercentInBar.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.showPercentInBar ? "checkmark.square.fill" : "square")
                        .font(.system(size: 11))
                        .foregroundColor(store.showPercentInBar ? CockpitTheme.inkPrimary : CockpitTheme.inkSecondary)
                    Text("Show %")
                        .font(.system(size: 10.5))
                        .foregroundColor(CockpitTheme.inkSecondary)
                }
            }
            .buttonStyle(.plain)

            Button {
                store.toggleLaunchAtLogin()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.launchAtLogin ? "checkmark.square.fill" : "square")
                        .font(.system(size: 11))
                        .foregroundColor(store.launchAtLogin ? CockpitTheme.inkPrimary : CockpitTheme.inkSecondary)
                    Text("At Login")
                        .font(.system(size: 10.5))
                        .foregroundColor(CockpitTheme.inkSecondary)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button("Activity Monitor") {
                store.openActivityMonitor()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(CockpitTheme.inkSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(CockpitTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(CockpitTheme.border, lineWidth: 0.75)
                    )
            )

            Menu {
                Button {
                    store.toggleLaunchAtLogin()
                } label: {
                    if store.launchAtLogin {
                        Label("Launch at Login", systemImage: "checkmark")
                    } else {
                        Text("Launch at Login")
                    }
                }

                Divider()

                Button("Quit PulseRun") {
                    NSApp.terminate(nil)
                }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5))
                    .foregroundColor(CockpitTheme.inkSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

// MARK: - App Delegate & Adaptive Animation Loop

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var store: PulseStore!
    private var animTimer: Timer?
    private var frameIndex = 0
    private var sigilColorPhase: Double = 0.0
    private var globalClickMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = PulseStore()
        store.onVisualSettingsChanged = { [weak self] in
            self?.renderStatusFrame()
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover)
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        let hosting = NSHostingController(rootView: PulsePopoverView(store: store))
        if #available(macOS 13.0, *) {
            hosting.sizingOptions = .preferredContentSize
        }
        popover.contentViewController = hosting

        renderStatusFrame()
        scheduleNextFrame()
    }

    func applicationWillTerminate(_ notification: Notification) {
        animTimer?.invalidate()
        stopGlobalClickMonitor()
    }

    private func currentFrameInterval() -> TimeInterval {
        let cpu = max(0.0, min(100.0, store.cpuPercent))
        let norm = pow(cpu / 100.0, 0.72)
        let mult = store.paceProfile.intervalMultiplier

        if store.companion == .sleepToken {
            let base = 0.145 - norm * 0.115
            return max(0.022, base * mult)
        }
        if store.companion.isBand {
            let base = 0.130 - norm * 0.104
            return max(0.020, base * mult)
        }
        if cpu < 3.5 {
            return 0.90
        }
        let base = 0.300 - norm * 0.240
        return max(0.045, base * mult)
    }

    private func scheduleNextFrame() {
        animTimer?.invalidate()
        let interval = currentFrameInterval()
        animTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.store.companion == .sleepToken {
                self.frameIndex = (self.frameIndex + 1) % 48
                self.sigilColorPhase = (self.sigilColorPhase + 0.0095).truncatingRemainder(dividingBy: Double(CompanionSprites.SigilPalette.eras.count))
            } else {
                let count = max(1, CompanionSprites.shared.frames(for: self.store.companion).count)
                self.frameIndex = (self.frameIndex + 1) % count
            }
            self.renderStatusFrame()
            self.scheduleNextFrame()
        }
    }

    private func renderStatusFrame() {
        guard let button = statusItem.button else { return }
        let sleeping = !store.companion.isBand && (store.cpuPercent < 3.5)
        let sprites = CompanionSprites.shared

        if sleeping {
            button.image = sprites.sleepFrame(for: store.companion)
        } else if store.companion == .sleepToken {
            let phase = Double(frameIndex % 48) / 48.0
            button.image = sprites.renderSleepTokenFrame(phase: phase, colorPhase: sigilColorPhase, cpuPercent: store.cpuPercent)
        } else {
            let frames = sprites.frames(for: store.companion)
            if !frames.isEmpty {
                button.image = frames[frameIndex % frames.count]
            }
        }

        if store.showPercentInBar {
            button.imagePosition = .imageLeading
            button.title = String(format: " %.0f%%", store.cpuPercent)
        } else {
            button.imagePosition = .imageOnly
            button.title = ""
        }
        button.toolTip = String(format: "PulseRun (%@) — CPU %.0f%%", store.companion.rawValue, store.cpuPercent)
    }

    @objc private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            openPopover()
        }
    }

    private func openPopover() {
        guard let button = statusItem.button else { return }
        store.refreshAllForPopover()
        if let vc = popover.contentViewController {
            vc.view.layoutSubtreeIfNeeded()
            let fit = vc.view.fittingSize
            if fit.width > 0 && fit.height > 0 {
                popover.contentSize = fit
            }
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        startGlobalClickMonitor()
    }

    private func closePopover() {
        store.isPopoverOpen = false
        popover.performClose(nil)
        stopGlobalClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        store.isPopoverOpen = false
        stopGlobalClickMonitor()
    }

    private func startGlobalClickMonitor() {
        stopGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if let self = self, self.popover.isShown {
                self.closePopover()
            }
        }
    }

    private func stopGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
