import SwiftUI

/// Design system neobrutalism: warna datar dan jenuh, border hitam tebal, bayangan keras tanpa blur.
/// Satu sumber untuk warna, border, bayangan, radius, jarak, dan tipografi. Fitur tidak memakai angka lepas.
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

    /// Satu-satunya tebal border: kotak, tombol, chip, tag, badge.
    static let border: CGFloat = 2
    /// Satu-satunya offset bayangan keras.
    static let shadow: CGFloat = 3
    /// Garis pemisah di dalam kartu (bukan border).
    static let rule: CGFloat = 1

    /// Warna kartu bean. Sengaja tanpa oranye, ungu, dan pink karena itu warna metode (V60, Switch, espresso).
    static let beanColors: [Color] = [green, yellow, blue, lime]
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

/// Skala radius sudut.
enum NBRadius {
    /// 4: elemen dekoratif kecil (bar skor, bullet).
    static let xs: CGFloat = 4
    /// 10: chip segmen terpilih, tab folder.
    static let sm: CGFloat = 10
    /// 14: tombol, field, kotak di dalam kartu.
    static let md: CGFloat = 14
    /// 20: kartu dan panel.
    static let lg: CGFloat = 20
    /// Kapsul atau lingkaran.
    static let pill: CGFloat = 999
}

/// Skala jarak 4 pt. Fitur memakai token ini, bukan angka lepas.
enum NBSpace {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    /// Margin kiri-kanan halaman.
    static let screen = l
    /// Jarak antar section atau kartu.
    static let section = l
    /// Jarak antar elemen di dalam kartu.
    static let card = s
    /// Padding dalam kartu.
    static let cardPadding = m
    /// Jarak antar chip atau tombol berderet.
    static let item = xs
}

/// Skala tipografi. Setiap token terikat ke text style iOS sehingga ikut Dynamic Type
/// (dibatasi sampai xxxLarge lewat `nbTypeCap()`). Ukuran di komentar = ukuran pada setelan default.
extension Font {
    /// 28 bold. Judul halaman, sapaan, dan nama resep.
    static let nbTitle = Font.system(.title, design: .rounded, weight: .bold)
    /// 20 bold. Judul section, nama di kartu.
    static let nbH2 = Font.system(.title3, design: .rounded, weight: .bold)
    /// 16 semibold. Judul kartu dan baris.
    static let nbH3 = Font.system(.callout, design: .rounded, weight: .semibold)
    /// 15 semibold. Sub-judul kecil, link teks, tombol.
    static let nbStrong = Font.system(.subheadline, design: .rounded, weight: .semibold)
    /// 15 regular. Teks isi.
    static let nbBody = Font.system(.subheadline)
    /// 13 regular. Keterangan dan hint.
    static let nbSmall = Font.system(.footnote)
    /// 11 semibold mono. Label huruf kapital di atas field dan angka.
    static let nbLabel = Font.system(.caption2, design: .monospaced, weight: .semibold)

    /// 12 mono. Baris angka sekunder (dosis · rasio · waktu).
    static let nbMonoSmall = Font.system(.caption, design: .monospaced)
    /// 13 medium mono. Angka di chip dan ringkasan.
    static let nbMonoBody = Font.system(.footnote, design: .monospaced, weight: .medium)
    /// 16 semibold mono. Nilai di grid spesifikasi dan statistik.
    static let nbMonoValue = Font.system(.callout, design: .monospaced, weight: .semibold)
    /// 22 semibold mono. Rasio, klik giling, angka menonjol di kartu.
    static let nbMonoLarge = Font.system(.title2, design: .monospaced, weight: .semibold)
    /// 34 medium mono. Hanya untuk berat (gram).
    static let nbWeight = Font.system(.largeTitle, design: .monospaced, weight: .medium)
}

/// Font berukuran tetap yang tetap ikut Dynamic Type lewat @ScaledMetric.
/// Dipakai untuk angka yang lebih besar dari text style terbesar (timer brew).
private struct NBScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

// MARK: - Kotak

/// Kotak dengan isi, border hitam, dan bayangan keras. Sudah menyisakan ruang untuk bayangannya.
struct NBBox: ViewModifier {
    var fill: Color
    var radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return content
            .background(shape.fill(fill))
            .overlay(shape.stroke(NB.ink, lineWidth: NB.border))
            .background(shape.fill(NB.ink).offset(x: NB.shadow, y: NB.shadow))
            .padding(.trailing, NB.shadow)
            .padding(.bottom, NB.shadow)
    }
}

extension View {
    func nbBox(_ fill: Color = NB.surface, radius: CGFloat = NBRadius.lg) -> some View {
        modifier(NBBox(fill: fill, radius: radius))
    }

    /// Kotak kecil di dalam kartu: catatan, hint, atau field.
    func nbInset(_ fill: Color = NB.surface2) -> some View {
        self.padding(.horizontal, NBSpace.m)
            .padding(.vertical, NBSpace.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nbBox(fill, radius: NBRadius.md)
    }

    /// Gaya untuk TextField.
    func nbField(_ fill: Color = NB.surface2) -> some View {
        self.font(.nbBody).nbInset(fill)
    }

    /// Latar halaman standar.
    func nbScreen() -> some View {
        self.background(NB.bg.ignoresSafeArea())
    }

    /// Padding isi halaman yang bisa di-scroll.
    func nbPage(top: CGFloat = NBSpace.xs) -> some View {
        self.padding(.horizontal, NBSpace.screen)
            .padding(.top, top)
            .padding(.bottom, NBSpace.xxl)
    }

    /// Padding isi sheet.
    func nbSheetPage() -> some View {
        self.padding(.horizontal, NBSpace.screen)
            .padding(.top, NBSpace.xl)
            .padding(.bottom, NBSpace.xxl)
    }

    /// Batas atas Dynamic Type supaya layout padat tidak pecah.
    func nbTypeCap() -> some View {
        self.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Skala dapur, hanya untuk layar brew (dibaca dari jarak lengan).
    /// 88 mono. Timer brew.
    func nbKitchenTimerFont() -> some View {
        modifier(NBScaledFont(size: 88, weight: .bold, design: .monospaced, relativeTo: .largeTitle))
    }

    /// 72 mono. Target gram saat menuang.
    func nbKitchenTargetFont() -> some View {
        modifier(NBScaledFont(size: 72, weight: .bold, design: .monospaced, relativeTo: .largeTitle))
    }

    /// 28 mono. Hitung mundur ke langkah berikutnya.
    func nbKitchenCountdownFont() -> some View {
        modifier(NBScaledFont(size: 28, weight: .bold, design: .monospaced, relativeTo: .title))
    }

    /// 64 mono. Timer brew.
    func nbTimerFont() -> some View {
        modifier(NBScaledFont(size: 64, weight: .semibold, design: .monospaced, relativeTo: .largeTitle))
    }

    /// 44 mono. Target gram di layar brew.
    func nbTargetFont() -> some View {
        modifier(NBScaledFont(size: 44, weight: .semibold, design: .monospaced, relativeTo: .largeTitle))
    }
}

/// Kartu standar.
struct NBCard<Content: View>: View {
    var fill: Color = NB.surface
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.card) { content() }
            .padding(NBSpace.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nbBox(fill)
    }
}

// MARK: - Tombol

/// Animasi tekan: tombol turun masuk ke bayangannya.
private let nbPressAnimation = Animation.spring(response: 0.18, dampingFraction: 0.65)

struct NBButtonStyle: ButtonStyle {
    var fill: Color = NB.surface
    var radius: CGFloat = NBRadius.md
    var minHeight: CGFloat = 48
    var hPadding: CGFloat = NBSpace.m

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: radius)
        return configuration.label
            .font(.nbStrong)
            .foregroundStyle(NB.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, hPadding)
            .padding(.vertical, NBSpace.xs)
            .frame(minHeight: minHeight)
            .background(shape.fill(fill))
            .overlay(shape.stroke(NB.ink, lineWidth: NB.border))
            .offset(x: pressed ? NB.shadow : 0, y: pressed ? NB.shadow : 0)
            .background(shape.fill(NB.ink).offset(x: NB.shadow, y: NB.shadow))
            .padding(.trailing, NB.shadow)
            .padding(.bottom, NB.shadow)
            .animation(nbPressAnimation, value: pressed)
    }
}

/// Untuk kartu yang bisa diketuk (bayangannya ikut kartu): sedikit mengecil saat ditekan.
struct NBPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(nbPressAnimation, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == NBButtonStyle {
    static var nb: NBButtonStyle { NBButtonStyle() }
    static func nb(_ fill: Color) -> NBButtonStyle { NBButtonStyle(fill: fill) }
}

extension ButtonStyle where Self == NBPressStyle {
    static var nbPress: NBPressStyle { NBPressStyle() }
}

struct NBRoundButton: View {
    let systemName: String
    let label: String
    var fill: Color = NB.yellow
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(.callout, weight: .bold))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(NBButtonStyle(fill: fill, radius: NBRadius.pill, minHeight: 48, hPadding: NBSpace.s))
        .accessibilityLabel(label)
    }
}

struct NBChip: View {
    let title: String
    var selected: Bool = false
    var fill: Color = NB.lime
    var systemImage: String? = nil
    /// Padding lebih rapat untuk deretan chip pendek (misalnya pilihan dosis).
    var compact: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: NBSpace.xxs) {
                if let systemImage { Image(systemName: systemImage).font(.nbSmall.weight(.bold)) }
                Text(title).font(.nbMonoBody)
            }
            .fixedSize()
        }
        .buttonStyle(NBButtonStyle(fill: selected ? fill : NB.surface, radius: NBRadius.pill, minHeight: 44,
                                   hPadding: compact ? NBSpace.xs : NBSpace.s))
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Label, tag, badge

struct NBTag: View {
    let text: String
    var fill: Color = NB.surface
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: NBSpace.xxs) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.system(.caption2, design: .monospaced, weight: .semibold))
        .foregroundStyle(NB.ink)
        .padding(.horizontal, NBSpace.xs)
        .padding(.vertical, NBSpace.xxs)
        .background(Capsule().fill(fill))
        .overlay(Capsule().stroke(NB.ink, lineWidth: NB.border))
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

/// SF Symbol di dalam kotak berwarna dengan border dan bayangan. Ikon ikut Dynamic Type lewat @ScaledMetric.
struct NBIconBadge: View {
    let systemName: String
    var fill: Color = NB.yellow
    @ScaledMetric private var size: CGFloat = 32

    init(systemName: String, fill: Color = NB.yellow, size: CGFloat = 32) {
        self.systemName = systemName
        self.fill = fill
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(NB.ink)
            .frame(width: size, height: size)
            .nbBox(fill, radius: NBRadius.sm)
            .accessibilityHidden(true)
    }
}

/// Judul section atau kartu dengan badge ikon.
struct NBSectionHeader<Trailing: View>: View {
    let title: String
    let systemName: String
    var fill: Color = NB.yellow
    /// true untuk judul di dalam kartu (H3, badge lebih kecil).
    var compact = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: NBSpace.s) {
            NBIconBadge(systemName: systemName, fill: fill, size: compact ? 28 : 32)
            Text(title).font(compact ? .nbH3 : .nbH2).foregroundStyle(NB.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            trailing()
        }
    }
}

extension NBSectionHeader where Trailing == EmptyView {
    init(title: String, systemName: String, fill: Color = NB.yellow, compact: Bool = false) {
        self.init(title: title, systemName: systemName, fill: fill, compact: compact) { EmptyView() }
    }
}

/// Keadaan kosong: ilustrasi, judul, pesan, dan aksi opsional.
struct NBEmptyState<Action: View>: View {
    let art: NBArtKind
    let title: String
    let message: String
    var fill: Color = NB.yellow
    @ViewBuilder var action: () -> Action

    var body: some View {
        NBCard(fill: fill) {
            HStack(alignment: .top, spacing: NBSpace.m) {
                NBArt(art).frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: NBSpace.xs) {
                    Text(title).font(.nbH3).foregroundStyle(NB.ink)
                    Text(message).font(.nbBody).foregroundStyle(NB.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            action()
        }
    }
}

extension NBEmptyState where Action == EmptyView {
    init(art: NBArtKind, title: String, message: String, fill: Color = NB.yellow) {
        self.init(art: art, title: title, message: message, fill: fill) { EmptyView() }
    }
}

// MARK: - Segmen

/// Segmented control neobrutalism.
struct NBSegment<T: Hashable>: View {
    let options: [(value: T, title: String)]
    @Binding var selection: T
    var disabled: Bool = false
    var accent: Color = NB.yellow

    var body: some View {
        // Satu baris kalau label muat utuh; kalau teks besar, jadi grid dua kolom (tanpa memotong kata).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NBSpace.xxs) { buttons(fixed: true) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: NBSpace.xxs), GridItem(.flexible(), spacing: NBSpace.xxs)],
                      spacing: NBSpace.xxs) { buttons(fixed: false) }
        }
        .padding(NBSpace.xxs)
        .background(RoundedRectangle(cornerRadius: NBRadius.md).fill(NB.surface))
        .overlay(RoundedRectangle(cornerRadius: NBRadius.md).stroke(NB.ink, lineWidth: NB.border))
        .animation(nbPressAnimation, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
        .opacity(disabled ? 0.45 : 1)
    }

    private func buttons(fixed: Bool) -> some View {
        ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
            let on = opt.value == selection
            Button {
                selection = opt.value
            } label: {
                Text(opt.title)
                    .font(.system(.subheadline, design: .rounded, weight: on ? .bold : .medium))
                    .foregroundStyle(NB.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: fixed, vertical: false)
                    .padding(.horizontal, NBSpace.xs)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: NBRadius.sm).fill(on ? accent : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: NBRadius.sm).stroke(on ? NB.ink : Color.clear, lineWidth: NB.border))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

// MARK: - Layout

/// Layout yang membungkus ke baris berikutnya (untuk chip).
struct FlowLayout: Layout {
    var spacing: CGFloat = NBSpace.xs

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

// MARK: - Header halaman

/// Kapsul kecil di atas judul halaman.
struct NBKicker: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.nbLabel)
            .tracking(1)
            .foregroundStyle(NB.ink)
            .padding(.horizontal, NBSpace.s)
            .padding(.vertical, NBSpace.xxs)
            .background(Capsule().fill(NB.lime))
            .overlay(Capsule().stroke(NB.ink, lineWidth: NB.border))
    }
}

struct NBHeader: View {
    let kicker: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.xs) {
            NBKicker(text: kicker)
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
