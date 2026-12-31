import BookCore
import SwiftUI

/// What can be printed: the printers, those of the Mac's region first, each with its sizes by shape. For a new book, and in the print check.
struct SizeChooser: View {
    private static let waiting = "later"
    /// nil while the printer is not decided; then `later` is the shape.
    let chosen: PrintProduct?, later: PrintProduct.Shape?, isCalm: Bool
    let choose: (PrintProduct) -> Void
    /// Without it there is no way to leave the printer open.
    var wait: ((PrintProduct.Shape) -> Void)?
    /// In a panel that is only as high as it needs to be: how high the list may get. nil takes the room it is given.
    let most: Double?
    @State private var high = 420.0
    /// The printer whose sizes are shown; one at a time.
    @State private var open: String?

    init(chosen: PrintProduct?, later: PrintProduct.Shape? = nil, isCalm: Bool, most: Double? = nil, choose: @escaping (PrintProduct) -> Void, wait: ((PrintProduct.Shape) -> Void)? = nil) {
        self.chosen = chosen; self.later = later; self.isCalm = isCalm; self.most = most; self.choose = choose; self.wait = wait
        _open = State(initialValue: chosen?.printer ?? (wait == nil ? nil : Self.waiting))
    }

    var body: some View {
        let region = Locale.current.region?.identifier
        ScrollViewReader { list in
            ScrollView {
                VStack(spacing: 6) {
                    if let wait {
                        group(Self.waiting, String(localized: "Decide Later"), isChosen: chosen == nil) {
                            VStack(alignment: .leading, spacing: 8) {
                                ShapePicker(chosen: later, choose: wait)
                                Text("Only the shape for now. Until you choose a printer, the book is counted and saved as for Saal.").font(.ui(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                            }
                        }
                    }
                    ForEach(PrintProduct.printers(in: region), id: \.self) { printer in
                        let only = PrintProduct.onlyRegion(of: printer)
                        group(printer, printer, detail: only != nil && only != region ? Text("Switzerland only") : nil, isChosen: chosen?.printer == printer) { sizes(printer, region) }
                    }
                }
                .padding(.vertical, 2)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { high = $0 }
            }
            .frame(height: most.map { CGFloat(min($0, high)) })
            .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all)
            .onAppear { if let open { list.scrollTo(open) } }
            .onChange(of: open) { if let open { withAnimation(isCalm ? nil : .snappy(duration: 0.25)) { list.scrollTo(open) } } }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Size and Printer")
    }

    private func group(_ id: String, _ name: String, detail: Text? = nil, isChosen: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        let isOpen = open == id
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(isCalm ? nil : .snappy(duration: 0.25)) { open = isOpen ? nil : id } } label: {
                HStack(spacing: 8) {
                    Text(name).font(.ui(size: 14, weight: .semibold))
                    Spacer(minLength: 8)
                    if let detail { detail.font(.ui(size: 12)).foregroundStyle(.secondary) }
                    if isChosen, !isOpen { Image(systemName: "checkmark").font(.ui(size: 12, weight: .bold)).foregroundStyle(.tint) }
                    Image(systemName: "chevron.right").font(.ui(size: 11, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .lineLimit(1).padding(.horizontal, 14).frame(height: ui(42)).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(isChosen ? .isSelected : [])
            if isOpen { content().padding(.horizontal, 8).padding(.bottom, 10).transition(.opacity) }
        }
        .background { RoundedRectangle(cornerRadius: 16).fill(.primary.opacity(0.05)) }.clipShape(.rect(cornerRadius: 16)).id(id)
    }

    private func sizes(_ printer: String, _ region: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // A book sold as 30 x 30 has pages of 29 x 29.
            Text("The real page size, and below it the printer’s name for it").font(.ui(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
            ForEach(PrintProduct.Shape.allCases, id: \.self) { shape in
                let all = PrintProduct.sizes(of: printer, shape, in: region)
                if !all.isEmpty {
                    Text(shape.name).font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 8).frame(height: ui(26), alignment: .bottomLeading).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
                    ForEach(all) { product in SizeRow(product: product, isOn: product == chosen) { choose(product) } }
                }
            }
        }
    }
}

/// One book: its page drawn as large as it is beside the others, the real size, and the printer's name for it.
private struct SizeRow: View {
    let product: PrintProduct, isOn: Bool, action: () -> Void
    @State private var isHovered = false

    var body: some View {
        let page = product.page ?? (width: 200, height: 200), k = 0.075
        Button(action: action) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5).fill(.primary.opacity(isOn ? 0.14 : 0.05)).strokeBorder(.primary.opacity(isOn ? 0.85 : 0.4), lineWidth: 1.2)
                    .frame(width: ui(page.width * k), height: ui(page.height * k)).frame(width: ui(31), height: ui(28))
                // One under the other: beside each other two sizes in cm are easily mistaken, and long names have no room.
                VStack(alignment: .leading, spacing: 1) {
                    Text(product.centimetres).font(.ui(size: 13, weight: .semibold)).monospacedDigit()
                    Text(product.called.withTimes).font(.ui(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "checkmark").font(.ui(size: 12, weight: .bold)).foregroundStyle(.tint).opacity(isOn ? 1 : 0).frame(width: ui(16))
            }
            .lineLimit(1).padding(.horizontal, 8).frame(height: ui(42)).contentShape(.rect)
            .background { RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(isOn ? 0.09 : isHovered ? 0.05 : 0)) }
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore).accessibilityLabel(product.called).accessibilityValue(product.centimetres).accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }
}

/// Which book the files are made for, and the way to all others.
struct PrintWith: View {
    let product: PrintProduct?, action: () -> Void

    var body: some View {
        let name = product.map { "\($0.printer) \($0.name.withTimes)" } ?? String(localized: "Decide Later")
        Button(action: action) {
            HStack(spacing: 6) {
                Text("Print With").foregroundStyle(.secondary).fixedSize()
                Spacer(minLength: 0)
                Text(name).fontWeight(.medium).truncationMode(.middle)
                Image(systemName: "chevron.right").font(.ui(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .lineLimit(1).font(.ui(size: 13)).padding(.horizontal, 13).frame(maxWidth: .infinity).frame(height: ui(36))
            .background { Capsule().fill(.primary.opacity(0.06)) }.contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityLabel("Print With").accessibilityValue(name).help("Size and Printer")
    }
}

private extension String {
    /// "30 × 30 cm", set like the sizes beside it.
    var withTimes: String { replacing(" x ", with: " × ") }
}

extension PrintProduct {
    /// A finished page as it is measured: "20.5 × 27 cm".
    var centimetres: String {
        guard let page else { return name }
        func cm(_ mm: Double) -> String { (mm / 10).formatted(.number.precision(.fractionLength(0...1))) }
        return String(localized: "\(cm(page.width)) × \(cm(page.height)) cm")
    }
}
