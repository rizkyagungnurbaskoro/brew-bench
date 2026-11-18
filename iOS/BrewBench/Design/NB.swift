import SwiftUI

/// Design system neobrutalism: border hitam tebal, bayangan keras tanpa blur, warna jenuh.
enum NB {
    static let bg = Color(hex: 0xFFF6DC)
    static let surface = Color.white
    static let surface2 = Color(hex: 0xF2EAD3)
    static let ink = Color(hex: 0x111111)
    static let muted = Color(hex: 0x434343)
    static let yellow = Color(hex: 0xFFD21F)
    static let purple = Color(hex: 0xB9A6FF)
    static let lime = Color(hex: 0xD4F53C)
    static let green = Color(hex: 0x5FD068)
    static let pink = Color(hex: 0xFF8FB1)
    static let orange = Color(hex: 0xFF8A4C)
    static let blue = Color(hex: 0x8FD3FF)
    static let border: CGFloat = 2.5

    static let beanColors: [Color] = [green, yellow, pink, blue, lime, purple]
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension Font {
    static let nbTitle = Font.system(size: 34, weight: .heavy, design: .rounded)
    static let nbH2 = Font.system(size: 22, weight: .heavy, design: .rounded)
    static let nbH3 = Font.system(size: 17, weight: .heavy, design: .rounded)
    static let nbBody = Font.system(size: 15, weight: .regular, design: .default)
    static let nbSmall = Font.system(size: 13, weight: .regular, design: .default)
    static let nbLabel = Font.system(size: 12, weight: .semibold, design: .monospaced)
    static func nbMono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        Font.system(size: size, weight: weight, design: .monospaced)
    }
}

/// Kotak dengan fill, border hitam, dan bayangan keras.
struct NBBox: ViewModifier {
    var fill: Color
    var radius: CGFloat
    var shadow: CGFloat

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(NB.ink, lineWidth: NB.border))
            .background(RoundedRectangle(cornerRadius: radius).fill(NB.ink).offset(x: shadow, y: shadow))
    }
}

extension View {
    func nbBox(_ fill: Color = NB.surface, radius: CGFloat = 18, shadow: CGFloat = 4) -> some View {
        modifier(NBBox(fill: fill, radius: radius, shadow: shadow))
    }

    /// Latar halaman standar.
    func nbScreen() -> some View {
        self.background(NB.bg.ignoresSafeArea())
    }
}

/// Kartu standar dengan padding.
struct NBCard<Content: View>: View {
    var fill: Color = NB.surface
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nbBox(fill)
            .padding(.trailing, 4)
            .padding(.bottom, 4)
    }
}

struct NBButtonStyle: ButtonStyle {
    var fill: Color = NB.surface
    var radius: CGFloat = 14
    var minHeight: CGFloat = 48

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(NB.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: minHeight)
            .background(RoundedRectangle(cornerRadius: radius).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(NB.ink, lineWidth: NB.border))
            .offset(x: pressed ? 3 : 0, y: pressed ? 3 : 0)
            .background(RoundedRectangle(cornerRadius: radius).fill(NB.ink).offset(x: 3, y: 3))
            .padding(.trailing, 3)
            .padding(.bottom, 3)
    }
}

extension ButtonStyle where Self == NBButtonStyle {
    static var nb: NBButtonStyle { NBButtonStyle() }
    static func nb(_ fill: Color) -> NBButtonStyle { NBButtonStyle(fill: fill) }
}

struct NBRoundButton: View {
    let systemName: String
    let label: String
    var fill: Color = NB.yellow
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .heavy))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(NBButtonStyle(fill: fill, radius: 24, minHeight: 48))
        .accessibilityLabel(label)
    }
}

struct NBChip: View {
    let title: String
    var selected: Bool = false
    var fill: Color = NB.lime
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(NB.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(selected ? fill : NB.surface))
                .overlay(Capsule().stroke(NB.ink, lineWidth: NB.border))
                .background(Capsule().fill(NB.ink).offset(x: 2, y: 2))
                .padding(.trailing, 2)
                .padding(.bottom, 2)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct NBTag: View {
    let text: String
    var fill: Color = NB.surface

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(NB.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(Capsule().fill(fill))
            .overlay(Capsule().stroke(NB.ink, lineWidth: 2))
    }
}

struct NBLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.nbLabel)
            .tracking(0.8)
            .foregroundStyle(NB.ink)
    }
}

/// Segmented control neobrutalism.
struct NBSegment<T: Hashable>: View {
    let options: [(value: T, title: String)]
    @Binding var selection: T
    var disabled: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let on = opt.value == selection
                Button {
                    selection = opt.value
                } label: {
                    Text(opt.title)
                        .font(.system(size: 14, weight: on ? .heavy : .semibold, design: .rounded))
                        .foregroundStyle(NB.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 11).fill(on ? NB.yellow : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(on ? NB.ink : Color.clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16).fill(NB.surface))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(NB.ink, lineWidth: NB.border))
        .opacity(disabled ? 0.45 : 1)
    }
}

/// Layout yang membungkus ke baris berikutnya (untuk chip).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct NBHeader: View {
    let kicker: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(kicker.uppercased())
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(Capsule().fill(NB.lime))
                .overlay(Capsule().stroke(NB.ink, lineWidth: 2))
            Text(title).font(.nbTitle)
        }
        .foregroundStyle(NB.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

func configureAppearance() {
    let bar = UITabBarAppearance()
    bar.configureWithOpaqueBackground()
    bar.backgroundColor = UIColor(NB.ink)
    let normal = UIColor(white: 0.75, alpha: 1)
    let selected = UIColor(NB.yellow)
    for item in [bar.stackedLayoutAppearance, bar.inlineLayoutAppearance, bar.compactInlineLayoutAppearance] {
        item.normal.iconColor = normal
        item.normal.titleTextAttributes = [.foregroundColor: normal]
        item.selected.iconColor = selected
        item.selected.titleTextAttributes = [.foregroundColor: selected]
    }
    UITabBar.appearance().standardAppearance = bar
    UITabBar.appearance().scrollEdgeAppearance = bar

    let nav = UINavigationBarAppearance()
    nav.configureWithOpaqueBackground()
    nav.backgroundColor = UIColor(NB.bg)
    nav.shadowColor = UIColor(NB.ink)
    nav.titleTextAttributes = [.foregroundColor: UIColor(NB.ink)]
    UINavigationBar.appearance().standardAppearance = nav
    UINavigationBar.appearance().scrollEdgeAppearance = nav
    UINavigationBar.appearance().tintColor = UIColor(NB.ink)
}
