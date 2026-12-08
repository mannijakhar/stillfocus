import SwiftUI

/// Original vector window and trailing plant; all drawing stays inside the canvas.
struct FocusWindowIllustration: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 150, size.height / 180)
            context.translateBy(x: (size.width - 150 * scale) / 2, y: (size.height - 180 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let ink = GraphicsContext.Shading.color(focusAccent.opacity(0.95))
            func stroke(_ path: Path, width: CGFloat = 0.8) {
                context.stroke(path, with: ink, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func arch(_ inset: CGFloat) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: 18 + inset, y: 139))
                p.addLine(to: CGPoint(x: 18 + inset, y: 57))
                p.addCurve(to: CGPoint(x: 130 - inset, y: 57), control1: CGPoint(x: 18 + inset, y: -8 + inset), control2: CGPoint(x: 130 - inset, y: -8 + inset))
                p.addLine(to: CGPoint(x: 130 - inset, y: 139))
                p.closeSubpath()
                return p
            }
            context.fill(arch(4), with: .linearGradient(Gradient(colors: [focusAccent.opacity(0.055), .clear]), startPoint: CGPoint(x: 75, y: 10), endPoint: CGPoint(x: 75, y: 138)))
            stroke(arch(0)); stroke(arch(4), width: 0.6)
            stroke(Path(CGRect(x: 12, y: 139, width: 126, height: 5)))
            var hills = Path()
            hills.move(to: CGPoint(x: 22, y: 117))
            hills.addCurve(to: CGPoint(x: 126, y: 112), control1: CGPoint(x: 64, y: 88), control2: CGPoint(x: 74, y: 126))
            stroke(hills, width: 0.6)
            // Crescent drawn directly so it scales with the frame.
            var moon = Path()
            moon.move(to: CGPoint(x: 94, y: 35))
            moon.addCurve(to: CGPoint(x: 108, y: 54), control1: CGPoint(x: 79, y: 48), control2: CGPoint(x: 94, y: 66))
            moon.addCurve(to: CGPoint(x: 94, y: 35), control1: CGPoint(x: 94, y: 57), control2: CGPoint(x: 89, y: 45))
            context.fill(moon, with: ink)
            for (x, y) in [(46.0, 50.0), (66.0, 33.0), (40.0, 80.0), (76.0, 91.0)] {
                var star = Path()
                star.move(to: CGPoint(x: x - 2, y: y)); star.addLine(to: CGPoint(x: x + 2, y: y))
                star.move(to: CGPoint(x: x, y: y - 2)); star.addLine(to: CGPoint(x: x, y: y + 2))
                stroke(star, width: 0.6)
            }
            // Pot, stems and individually shaped leaves.
            var pot = Path()
            pot.move(to: CGPoint(x: 102, y: 132)); pot.addLine(to: CGPoint(x: 105, y: 142))
            pot.addLine(to: CGPoint(x: 119, y: 142)); pot.addLine(to: CGPoint(x: 122, y: 132)); pot.closeSubpath()
            stroke(pot)
            for (start, c1, c2, end) in [
                (CGPoint(x: 111, y: 132), CGPoint(x: 106, y: 119), CGPoint(x: 100, y: 112), CGPoint(x: 94, y: 107)),
                (CGPoint(x: 114, y: 132), CGPoint(x: 122, y: 116), CGPoint(x: 132, y: 118), CGPoint(x: 139, y: 124)),
                (CGPoint(x: 110, y: 134), CGPoint(x: 93, y: 143), CGPoint(x: 123, y: 155), CGPoint(x: 107, y: 174))
            ] {
                var stem = Path(); stem.move(to: start); stem.addCurve(to: end, control1: c1, control2: c2); stroke(stem)
            }
            for (x, y, dx, dy) in [(105.0,123.0,-12.0,-5.0),(102,117,2,-12),(97,111,-10,-5),(119,125,2,-13),(128,121,10,-6),(133,123,9,5),(106,142,-12,3),(109,150,11,-3),(112,158,-10,-5),(111,165,9,2),(109,170,-6,-5),(104,138,-13,-5),(107,146,12,3),(112,155,12,-8),(111,162,-12,3),(118,126,-8,-7),(99,114,-10,2)] {
                var leaf = Path(); leaf.move(to: CGPoint(x: x, y: y))
                leaf.addQuadCurve(to: CGPoint(x: x + dx, y: y + dy), control: CGPoint(x: x + dx - dy * 0.5, y: y + dy + dx * 0.5))
                leaf.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x + dx + dy * 0.4, y: y + dy - dx * 0.4))
                context.fill(leaf, with: .color(focusAccent.opacity(0.12)))
                stroke(leaf, width: 0.65)
                var vein = Path(); vein.move(to: CGPoint(x: x, y: y))
                vein.addQuadCurve(to: CGPoint(x: x + dx * 0.9, y: y + dy * 0.9), control: CGPoint(x: x + dx * 0.55 - dy * 0.12, y: y + dy * 0.55 + dx * 0.12))
                stroke(vein, width: 0.35)
            }
        }.accessibilityHidden(true)
    }
}
