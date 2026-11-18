import SwiftUI

/// Baris angka dengan tombol kurang dan tambah.
struct NBStepperRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var hint: String? = nil

    var body: some View {
        HStack(spacing: NBSpace.item) {
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                Text(title).font(.nbStrong).foregroundStyle(NB.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(value)").font(.nbMonoLarge).foregroundStyle(NB.ink).monospacedDigit()
                if let hint {
                    Text(hint).font(.nbSmall).foregroundStyle(NB.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NBRoundButton(systemName: "minus", label: "Kurangi \(title)") { value = max(range.lowerBound, value - 1) }
            NBRoundButton(systemName: "plus", label: "Tambah \(title)") { value = min(range.upperBound, value + 1) }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Toggle dengan judul dan keterangan.
struct NBToggleRow: View {
    let title: String
    var detail: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                Text(title).font(.nbStrong).foregroundStyle(NB.ink)
                if let detail {
                    Text(detail).font(.nbSmall).foregroundStyle(NB.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(NB.green)
        .frame(minHeight: 44)
    }
}
