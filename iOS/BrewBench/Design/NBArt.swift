import SwiftUI

/// Ilustrasi alat seduh yang digambar dengan Path, bergaya neobrutalism:
/// isi warna, garis tinta, dan bayangan keras. Tanpa aset gambar.
struct NBArtPart {
    var path: Path
    /// nil berarti hanya garis (tanpa isi dan tanpa bayangan).
    var fill: Color?
    /// Pengali tebal garis terhadap garis dasar.
    var weight: CGFloat = 1
}

enum NBArtKind: Hashable {
    case v60(fill: Color = NB.blue)
    case switchDripper(open: Bool)
    case kettle(tempControl: Bool = true)
    case scale
    case grinder
    case portafilter
    case espressoCup
    case bean
    case droplet
}

struct NBArt: View {
    let kind: NBArtKind

    init(_ kind: NBArtKind) { self.kind = kind }

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let r = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
                .insetBy(dx: side * 0.04, dy: side * 0.04)
            let line = max(1.25, side * 0.028)
            let shadow = max(1.5, side * 0.03)
            let parts = Self.parts(kind, in: r)
            for p in parts where p.fill != nil {
                ctx.fill(p.path.offsetBy(dx: shadow, dy: shadow), with: .color(NB.ink))
            }
            for p in parts {
                if let f = p.fill { ctx.fill(p.path, with: .color(f)) }
                ctx.stroke(p.path, with: .color(NB.ink),
                           style: StrokeStyle(lineWidth: line * p.weight, lineCap: .round, lineJoin: .round))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    // MARK: Gambar dalam koordinat 0...1

    private struct U {
        let r: CGRect
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat = 0) -> Path {
            Path(roundedRect: CGRect(x: r.minX + x * r.width, y: r.minY + y * r.height, width: w * r.width, height: h * r.height),
                 cornerRadius: radius * r.width)
        }
        func poly(_ pts: [(CGFloat, CGFloat)]) -> Path {
            var path = Path()
            path.addLines(pts.map { p($0.0, $0.1) })
            path.closeSubpath()
            return path
        }
        func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> Path {
            var path = Path()
            path.move(to: p(a.0, a.1))
            path.addLine(to: p(b.0, b.1))
            return path
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: r.minX + (x - radius) * r.width, y: r.minY + (y - radius) * r.height,
                                   width: 2 * radius * r.width, height: 2 * radius * r.height))
        }
        /// Tetesan air dengan ujung di atas.
        func drop(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> Path {
            var path = Path()
            path.move(to: p(x, y - s))
            path.addCurve(to: p(x, y + s * 0.8), control1: p(x + s * 0.9, y), control2: p(x + s * 0.8, y + s * 0.8))
            path.addCurve(to: p(x, y - s), control1: p(x - s * 0.8, y + s * 0.8), control2: p(x - s * 0.9, y))
            return path
        }
    }

    static func parts(_ kind: NBArtKind, in rect: CGRect) -> [NBArtPart] {
        let u = U(r: rect)
        switch kind {
        case .v60(let fill):
            return [
                // Cangkir di bawah dripper.
                NBArtPart(path: u.rect(0.28, 0.76, 0.44, 0.18, 0.05), fill: NB.surface2),
                // Pegangan.
                NBArtPart(path: u.rect(0.74, 0.30, 0.16, 0.20, 0.07), fill: nil, weight: 2.2),
                // Kerucut dan bibir.
                NBArtPart(path: u.poly([(0.16, 0.24), (0.84, 0.24), (0.60, 0.68), (0.40, 0.68)]), fill: fill),
                NBArtPart(path: u.rect(0.11, 0.17, 0.78, 0.08, 0.03), fill: fill),
                // Rusuk spiral.
                NBArtPart(path: u.line((0.32, 0.31), (0.45, 0.62)), fill: nil, weight: 0.7),
                NBArtPart(path: u.line((0.50, 0.31), (0.50, 0.62)), fill: nil, weight: 0.7),
                NBArtPart(path: u.line((0.68, 0.31), (0.55, 0.62)), fill: nil, weight: 0.7),
                // Alas.
                NBArtPart(path: u.rect(0.24, 0.68, 0.52, 0.07, 0.03), fill: fill),
            ]

        case .switchDripper(let open):
            var parts = [
                NBArtPart(path: u.poly([(0.18, 0.18), (0.82, 0.18), (0.60, 0.56), (0.40, 0.56)]), fill: NB.blue),
                NBArtPart(path: u.rect(0.13, 0.11, 0.74, 0.08, 0.03), fill: NB.blue),
                NBArtPart(path: u.line((0.34, 0.25), (0.45, 0.51)), fill: nil, weight: 0.7),
                NBArtPart(path: u.line((0.66, 0.25), (0.55, 0.51)), fill: nil, weight: 0.7),
                // Kerah Switch dengan katup bola.
                NBArtPart(path: u.rect(0.24, 0.55, 0.52, 0.26, 0.07), fill: NB.surface2),
                NBArtPart(path: u.circle(0.50, open ? 0.64 : 0.70, 0.065), fill: NB.surface),
            ]
            // Tuas: datar saat tutup, turun saat buka.
            parts.append(open
                ? NBArtPart(path: u.rect(0.75, 0.64, 0.08, 0.20, 0.03), fill: NB.green)
                : NBArtPart(path: u.rect(0.75, 0.62, 0.18, 0.08, 0.03), fill: NB.orange))
            if open {
                parts.append(NBArtPart(path: u.drop(0.50, 0.90, 0.05), fill: NB.blue))
            } else {
                parts.append(NBArtPart(path: u.line((0.40, 0.88), (0.60, 0.88)), fill: nil, weight: 1.6))
            }
            return parts

        case .kettle(let tempControl):
            var spout = Path()
            spout.move(to: u.p(0.27, 0.76))
            spout.addCurve(to: u.p(0.10, 0.40), control1: u.p(0.10, 0.74), control2: u.p(0.06, 0.52))
            spout.addQuadCurve(to: u.p(0.03, 0.39), control: u.p(0.09, 0.31))
            var handle = Path()
            handle.move(to: u.p(0.78, 0.46))
            handle.addQuadCurve(to: u.p(0.82, 0.80), control: u.p(1.0, 0.60))
            var parts = [
                NBArtPart(path: spout, fill: nil, weight: 2.4),
                NBArtPart(path: handle, fill: nil, weight: 2.4),
                NBArtPart(path: u.poly([(0.30, 0.40), (0.78, 0.40), (0.85, 0.86), (0.23, 0.86)]), fill: NB.orange),
                NBArtPart(path: u.rect(0.33, 0.33, 0.42, 0.08, 0.03), fill: NB.orange),
                NBArtPart(path: u.circle(0.54, 0.29, 0.04), fill: NB.ink),
            ]
            if tempControl {
                parts.append(NBArtPart(path: u.rect(0.42, 0.56, 0.24, 0.11, 0.025), fill: NB.lime))
            }
            return parts

        case .scale:
            return [
                NBArtPart(path: u.rect(0.08, 0.46, 0.84, 0.32, 0.06), fill: NB.surface),
                NBArtPart(path: u.rect(0.13, 0.38, 0.74, 0.09, 0.03), fill: NB.surface2),
                NBArtPart(path: u.rect(0.18, 0.55, 0.40, 0.15, 0.03), fill: NB.lime),
                NBArtPart(path: u.line((0.25, 0.625), (0.31, 0.625)), fill: nil, weight: 1.2),
                NBArtPart(path: u.line((0.36, 0.625), (0.42, 0.625)), fill: nil, weight: 1.2),
                NBArtPart(path: u.line((0.47, 0.625), (0.51, 0.625)), fill: nil, weight: 1.2),
                NBArtPart(path: u.circle(0.70, 0.625, 0.05), fill: NB.yellow),
                NBArtPart(path: u.circle(0.83, 0.625, 0.05), fill: NB.pink),
            ]

        case .grinder:
            var parts = [
                // Engkol.
                NBArtPart(path: u.line((0.50, 0.26), (0.50, 0.17)), fill: nil, weight: 1.6),
                NBArtPart(path: u.line((0.50, 0.17), (0.80, 0.11)), fill: nil, weight: 2),
                NBArtPart(path: u.rect(0.77, 0.03, 0.09, 0.13, 0.04), fill: NB.yellow),
                // Badan, tutup, dan cincin setelan.
                NBArtPart(path: u.rect(0.31, 0.32, 0.38, 0.60, 0.07), fill: NB.surface),
                NBArtPart(path: u.rect(0.28, 0.25, 0.44, 0.09, 0.03), fill: NB.surface2),
                NBArtPart(path: u.rect(0.29, 0.52, 0.42, 0.13, 0.03), fill: NB.purple),
            ]
            for i in 0..<6 {
                let x = 0.36 + CGFloat(i) * 0.056
                parts.append(NBArtPart(path: u.line((x, 0.55), (x, 0.62)), fill: nil, weight: 0.7))
            }
            parts.append(NBArtPart(path: u.rect(0.31, 0.80, 0.38, 0.12, 0.05), fill: NB.surface2))
            return parts

        case .portafilter:
            return [
                // Gagang.
                NBArtPart(path: u.poly([(0.52, 0.44), (0.95, 0.60), (0.92, 0.70), (0.50, 0.55)]), fill: NB.pink),
                // Basket dan bibir.
                NBArtPart(path: u.poly([(0.08, 0.42), (0.56, 0.42), (0.51, 0.62), (0.13, 0.62)]), fill: NB.surface2),
                NBArtPart(path: u.rect(0.04, 0.36, 0.56, 0.07, 0.03), fill: NB.surface2),
                // Corong ganda.
                NBArtPart(path: u.rect(0.20, 0.62, 0.06, 0.09, 0.015), fill: NB.surface2),
                NBArtPart(path: u.rect(0.36, 0.62, 0.06, 0.09, 0.015), fill: NB.surface2),
                NBArtPart(path: u.drop(0.23, 0.83, 0.04), fill: NB.orange),
                NBArtPart(path: u.drop(0.39, 0.83, 0.04), fill: NB.orange),
            ]

        case .espressoCup:
            var cup = Path()
            cup.move(to: u.p(0.24, 0.38))
            cup.addLine(to: u.p(0.70, 0.38))
            cup.addCurve(to: u.p(0.47, 0.78), control1: u.p(0.70, 0.66), control2: u.p(0.62, 0.78))
            cup.addCurve(to: u.p(0.24, 0.38), control1: u.p(0.32, 0.78), control2: u.p(0.24, 0.66))
            cup.closeSubpath()
            var steam = Path()
            steam.move(to: u.p(0.40, 0.30))
            steam.addCurve(to: u.p(0.42, 0.10), control1: u.p(0.34, 0.24), control2: u.p(0.48, 0.16))
            var steam2 = Path()
            steam2.move(to: u.p(0.54, 0.30))
            steam2.addCurve(to: u.p(0.56, 0.12), control1: u.p(0.48, 0.24), control2: u.p(0.62, 0.18))
            return [
                NBArtPart(path: u.rect(0.08, 0.78, 0.80, 0.09, 0.045), fill: NB.surface2),
                NBArtPart(path: u.rect(0.64, 0.44, 0.17, 0.17, 0.08), fill: nil, weight: 2.2),
                NBArtPart(path: cup, fill: NB.surface),
                NBArtPart(path: u.rect(0.26, 0.36, 0.42, 0.07, 0.035), fill: NB.orange),
                NBArtPart(path: steam, fill: nil, weight: 1.1),
                NBArtPart(path: steam2, fill: nil, weight: 1.1),
            ]

        case .bean:
            let bean = Path(ellipseIn: CGRect(x: rect.minX + 0.18 * rect.width, y: rect.minY + 0.10 * rect.height,
                                              width: 0.64 * rect.width, height: 0.80 * rect.height))
                .applying(rotation(-28, around: u.p(0.5, 0.5)))
            var crease = Path()
            crease.move(to: u.p(0.50, 0.16))
            crease.addCurve(to: u.p(0.50, 0.84), control1: u.p(0.36, 0.40), control2: u.p(0.64, 0.60))
            return [
                NBArtPart(path: bean, fill: NB.orange),
                NBArtPart(path: crease.applying(rotation(-28, around: u.p(0.5, 0.5))), fill: nil, weight: 1.3),
            ]

        case .droplet:
            return [
                NBArtPart(path: u.drop(0.5, 0.48, 0.36), fill: NB.blue),
                NBArtPart(path: u.circle(0.40, 0.56, 0.05), fill: NB.surface),
            ]
        }
    }
}

private func rotation(_ degrees: CGFloat, around c: CGPoint) -> CGAffineTransform {
    CGAffineTransform(translationX: c.x, y: c.y).rotated(by: degrees * .pi / 180).translatedBy(x: -c.x, y: -c.y)
}

extension NBArtKind {
    /// Ilustrasi metode untuk sebuah resep.
    static func method(for r: RecipeSummary) -> NBArtKind { BrewMethod(r).art }
}

/// Ilustrasi di dalam kotak berwarna metode, untuk badge di baris dan kartu.
struct NBArtBadge: View {
    let kind: NBArtKind
    var fill: Color = NB.surface
    var size: CGFloat = 40

    var body: some View {
        NBArt(kind)
            .padding(size * 0.1)
            .frame(width: size, height: size)
            .nbBox(fill, radius: NBRadius.md)
            .accessibilityHidden(true)
    }
}

/// Badge metode untuk sebuah resep, dengan warna metode.
struct NBMethodBadge: View {
    let method: BrewMethod
    var size: CGFloat = 40
    var body: some View { NBArtBadge(kind: method.art, fill: method.color, size: size) }
}

#Preview {
    LazyVGrid(columns: [GridItem(), GridItem(), GridItem()]) {
        ForEach([NBArtKind.v60(), .switchDripper(open: false), .switchDripper(open: true),
                 .kettle(), .scale, .grinder, .portafilter, .espressoCup, .bean, .droplet], id: \.self) { NBArt($0).frame(height: 110) }
    }
    .padding()
    .background(NB.bg)
}
