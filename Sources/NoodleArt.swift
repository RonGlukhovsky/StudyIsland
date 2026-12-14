import SwiftUI

/// Noodle the ramen noodle: 5 cooking stages, drawn from small SVG drawings (a 72×80 box).
///   1 dry · 2 cooked · 3 in the bowl · 4 with toppings · 5 full ramen
/// The face (eyes + smile) is on the noodle in every stage.
struct NoodleArt: View {
    var stage: Int

    var body: some View {
        Canvas { ctx, size in
            // Fit the 72×80 drawing, standing on the bottom edge.
            let s = min(size.width / 72, size.height / 80)
            ctx.translateBy(x: (size.width - 72 * s) / 2, y: size.height - 80 * s)
            ctx.scaleBy(x: s, y: s)
            Self.draw(stage: max(1, min(5, stage)), in: &ctx)
        }
    }

    // Colors from the design
    static let ink = Color(hex: 0x2B1B12)
    static let noodle = Color(hex: 0xF5C451)
    static let noodleMid = Color(hex: 0xF7CC5E)
    static let bowl = Color(hex: 0xD9534F)
    static let rim = Color(hex: 0xB83F3B)

    static func draw(stage: Int, in ctx: inout GraphicsContext) {
        func stroke(_ d: String, _ color: Color, _ width: CGFloat) {
            ctx.stroke(SVGPath.parse(d), with: .color(color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color))
        }

        switch stage {
        case 1:  // dry: a straight stick
            ctx.fill(Path(roundedRect: CGRect(x: 31, y: 8, width: 10, height: 64), cornerRadius: 5),
                     with: .color(Color(hex: 0xF2D58A)))
            dot(33, 30, 2.5, ink); dot(40, 30, 2.5, ink)
            stroke("M33 37q3.5 3 7 0", ink, 2)
        case 2:  // cooked: one wavy noodle
            stroke("M36 8c10 8-10 16 0 24s-10 16 0 24 6 12 0 16", noodle, 10)
            dot(31, 30, 2.5, ink); dot(40, 30, 2.5, ink)
            stroke("M32 37q4 4 8 0", ink, 2)
        default: // 3–5: three noodles in a bowl (+ toppings, + steam and chopsticks)
            if stage >= 5 {
                stroke("M24 12q-4-5 0-10M36 10q-4-5 0-10M48 12q-4-5 0-10", Color(hex: 0xC9B8A6), 2.2)
            }
            if stage >= 4 {  // nori, behind the noodles
                var nori = ctx
                nori.translateBy(x: 14, y: 36); nori.rotate(by: .degrees(-10)); nori.translateBy(x: -14, y: -36)
                nori.fill(Path(roundedRect: CGRect(x: 9, y: 22, width: 10, height: 28), cornerRadius: 1.5),
                          with: .color(Color(hex: 0x2F4A3A)))
            }
            stroke("M23 50c-6-6 6-10 0-16s6-10 0-16", noodle, 6)
            stroke("M49 50c6-6-6-10 0-16s-6-10 0-16", noodle, 6)
            stroke("M36 50c8-6-8-10 0-16s-8-10 0-16", noodleMid, 9)
            dot(32.5, 24, 2.2, ink); dot(39.5, 24, 2.2, ink)
            stroke("M33 30q3.5 3 7 0", ink, 1.8)
            if stage >= 5 {  // chopsticks going into the bowl
                stroke("M68 6L52 40M71 11L56 42", Color(hex: 0x8A4B1F), 3)
            }
            ctx.fill(SVGPath.parse("M6 46h60c0 18-12 28-30 28S6 64 6 46z"), with: .color(bowl))
            stroke("M6 46h60", rim, 2)
            if stage >= 4 {  // toppings peeking over the rim
                // Narutomaki: white disc with a pink spiral
                let disc = Path(ellipseIn: CGRect(x: 39, y: 40, width: 12, height: 12))
                ctx.fill(disc, with: .color(.white))
                ctx.stroke(disc, with: .color(Color(hex: 0xE9E1D3)), lineWidth: 1)
                ctx.stroke(spiral(center: CGPoint(x: 45, y: 46), turns: 1.6, radius: 4),
                           with: .color(Color(hex: 0xE8789A)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                // Half a soft egg
                let egg = Path(ellipseIn: CGRect(x: 50, y: 37.5, width: 16, height: 13))
                ctx.fill(egg, with: .color(.white))
                ctx.stroke(egg, with: .color(Color(hex: 0xE9E1D3)), lineWidth: 1)
                dot(58, 44, 3.6, Color(hex: 0xF39C12))
                dot(57, 43, 1.4, Color(hex: 0xFBC56B))
            }
        }
    }

    private static func spiral(center: CGPoint, turns: Double, radius: Double) -> Path {
        var p = Path()
        let steps = 60
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let angle = t * turns * 2 * .pi
            let r = 0.6 + t * (radius - 0.6)
            let pt = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// A tiny SVG path reader: M L H V C S Q Z (upper = absolute, lower = relative), with repeats.
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var tokens: [String] = []
        var number = ""
        func flush() { if !number.isEmpty { tokens.append(number); number = "" } }
        for ch in d {
            if ch.isLetter { flush(); tokens.append(String(ch)) }
            else if ch == "-" { flush(); number = "-" }
            else if ch == "." && number.contains(".") { flush(); number = "." }
            else if ch.isNumber || ch == "." { number.append(ch) }
            else { flush() }
        }
        flush()

        var path = Path()
        var i = 0, cmd = "M"
        var cur = CGPoint.zero, start = CGPoint.zero, lastControl: CGPoint?
        func num() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i]) ?? 0) }
        func pt(_ rel: Bool) -> CGPoint {
            let x = num(), y = num()
            return rel ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y)
        }
        while i < tokens.count {
            if tokens[i].first!.isLetter { cmd = tokens[i]; i += 1 }
            let rel = cmd == cmd.lowercased()
            switch cmd.uppercased() {
            case "M":
                cur = pt(rel); start = cur; path.move(to: cur)
                cmd = rel ? "l" : "L"        // more numbers after M = lines
                lastControl = nil
            case "L": cur = pt(rel); path.addLine(to: cur); lastControl = nil
            case "H": let x = num(); cur.x = rel ? cur.x + x : x; path.addLine(to: cur); lastControl = nil
            case "V": let y = num(); cur.y = rel ? cur.y + y : y; path.addLine(to: cur); lastControl = nil
            case "C":
                let c1 = pt(rel), c2 = pt(rel), end = pt(rel)
                path.addCurve(to: end, control1: c1, control2: c2); cur = end; lastControl = c2
            case "S":
                let c1 = lastControl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = pt(rel), end = pt(rel)
                path.addCurve(to: end, control1: c1, control2: c2); cur = end; lastControl = c2
            case "Q":
                let c = pt(rel), end = pt(rel)
                path.addQuadCurve(to: end, control: c); cur = end; lastControl = nil
            case "Z":
                path.closeSubpath(); cur = start; lastControl = nil
                if i < tokens.count, !tokens[i].first!.isLetter { i += 1 }   // stray number
            default:
                i += 1
            }
        }
        return path
    }
}
