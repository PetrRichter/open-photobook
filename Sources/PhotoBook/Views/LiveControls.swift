import SwiftUI

/// Next to the view switch: where the photos in the grid come from, and a filter for those that are not in the book.
struct LiveControls: View {
    let model: BookModel, stage: Stage, live: LivePlacement

    var body: some View {
        let shown = live.shown, this = String(localized: "This Book"), name = shown.source == .year ? this : shown.sourceName
        HStack(spacing: 2) {
            Menu {
                Button(this) { live.show(.year, name: this, albums: [], on: stage) }
                Button("All Photos") { live.show(.all, name: String(localized: "All Photos"), albums: [nil], on: stage) }
                Divider()
                ForEach(model.folders) { AlbumItem(album: $0, show: show) }
            } label: {
                HStack(spacing: 6) {
                    ZStack {
                        Image(systemName: "photo.on.rectangle").opacity(shown.isLoading ? 0 : 1)
                        if shown.isLoading { ProgressView().controlSize(.mini) }
                    }
                    .frame(width: 20)
                    Text(name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 150).fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.down").font(.ui(size: 9, weight: .bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, ui(12)).frame(height: ui(36)).contentShape(.capsule)
            }
            .menuStyle(.button).buttonStyle(.plain).pointed(Capsule()).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Photos from \(name)").help("Where the photos come from")

            Button { live.setOnlyLoose(!shown.isOnlyLoose, on: stage) } label: {
                Text("Not in Book").padding(.horizontal, ui(14)).frame(height: ui(36)).contentShape(.capsule)
                    .foregroundStyle(shown.isOnlyLoose ? .white : .primary)
                    .background { if shown.isOnlyLoose { Capsule().fill(.tint) } }
            }
            .buttonStyle(.plain).pointed(Capsule(), unless: shown.isOnlyLoose).accessibilityAddTraits(shown.isOnlyLoose ? .isSelected : []).help("Show only photos that are not in the book")
        }
        .font(.ui(size: 13, weight: .medium))
        .padding(5).glassEffect(.regular.interactive(), in: .capsule)
    }
    private func show(_ album: Album) {
        live.show(album.isFolder ? .folder(album.id) : .album(album.id), name: album.name, albums: album.albums.map(\.id), on: stage)
    }
}

/// An album, or a folder with everything in it first.
private struct AlbumItem: View {
    let album: Album, show: (Album) -> Void
    var body: some View {
        if let children = album.children {
            Menu(album.name) {
                Button("All of “\(album.name)”") { show(album) }
                Divider()
                ForEach(children) { AlbumItem(album: $0, show: show) }
            }
        } else { Button(album.name) { show(album) } }
    }
}

/// The glass between photos and book. The stage itself follows the hand; this is only its picture, and its keys.
struct LiveDivider: View {
    let shown: LivePlacement.Shown, nudge: (Double) -> Void
    @Environment(\.accessibilityReduceMotion) private var isCalm
    @FocusState private var isFocused: Bool

    var body: some View {
        let isLit = shown.nearSplit || shown.isSplitting || isFocused
        ZStack {
            Color.clear.frame(width: 6).glassEffect(.regular, in: .rect(cornerRadius: 3))
            Capsule().fill(isLit ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 4, height: 26)
                .frame(width: 24, height: 58).glassEffect(.regular, in: .capsule)
                .opacity(shown.isCovered ? 0 : 1).animation(.smooth(duration: 0.2), value: shown.isCovered)
                .scaleEffect(shown.isSplitting ? 1.18 : isLit ? 1.1 : 1)
                .animation(isCalm ? nil : .spring(duration: 0.35, bounce: 0.4), value: isLit)
                .animation(isCalm ? nil : .spring(duration: 0.35, bounce: 0.4), value: shown.isSplitting)
        }
        .frame(width: 34, height: max(shown.height, 1))
        .opacity(shown.isHere ? 1 : 0).animation(.smooth(duration: 0.3), value: shown.isHere)
        .accessibilityElement().accessibilityLabel("Photos and book").accessibilityValue(shown.share.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { nudge($0 == .increment ? 0.08 : -0.08) }
        .focusable().focused($isFocused).focusEffectDisabled()  // the handle shows it
        .onMoveCommand { if $0 == .left { nudge(-0.08) } else if $0 == .right { nudge(0.08) } }
    }
}

/// Where the grid is in a long list, with the month while it is moved.
struct LiveThumb: View {
    let shown: LivePlacement.Shown

    var body: some View {
        Capsule().fill(shown.isThumbHeld ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.55))).frame(width: 6, height: 44).frame(width: 14, height: 54)
            .glassEffect(.regular, in: .capsule)
            .overlay(alignment: .trailing) {
                if shown.isThumbHeld, !shown.date.isEmpty {
                    Text(shown.date).font(.ui(size: 15, weight: .semibold)).monospacedDigit().fixedSize().padding(.horizontal, ui(14)).frame(height: ui(34)).glassEffect(.regular, in: .capsule).offset(x: -24)
                }
            }
            .opacity(shown.hasThumb ? 1 : 0).animation(.smooth(duration: 0.25), value: shown.hasThumb)
            .accessibilityHidden(true)
    }
}

/// Under the book: which pages are open, and one spread on or back.
struct LivePages: View {
    let shown: LivePlacement.Shown, turn: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button("Previous pages", "chevron.left", -1).disabled(shown.isFirst)
            Text(shown.pages).font(.ui(size: 13, weight: .semibold)).monospacedDigit().frame(width: ui(78))
            button("Next pages", "chevron.right", 1).disabled(shown.isLast)
        }
        .frame(height: ui(34)).glassEffect(.regular.interactive(), in: .capsule).fixedSize().padding(4)
        .opacity(shown.isHere ? 1 : 0).animation(.smooth(duration: 0.3), value: shown.isHere)
        .opacity(shown.arePagesCovered ? 0 : 1).animation(.smooth(duration: 0.2), value: shown.arePagesCovered)
    }
    private func button(_ name: LocalizedStringKey, _ icon: String, _ step: Int) -> some View {
        Button { turn(step) } label: { Image(systemName: icon).font(.ui(size: 12, weight: .semibold)).frame(width: ui(36), height: ui(34)).contentShape(.capsule) }
            .buttonStyle(.plain).pointed(Capsule()).foregroundStyle(.secondary).accessibilityLabel(name).help(name)
    }
}

/// In the middle of a grid without photos, in the words of the side bar.
struct LiveEmpty: View {
    let shown: LivePlacement.Shown
    var body: some View {
        Text(shown.empty == .allUsed ? "All of them are in the book" : "No photos here").font(.ui(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).frame(width: ui(190))
    }
}

/// Under the small spread beside a photo.
struct LiveCaption: View {
    let shown: LivePlacement.Shown
    var body: some View {
        HStack(spacing: 10) {
            Text(shown.peek.name).fontWeight(.semibold).lineLimit(1)
            Text(shown.peek.pages).foregroundStyle(.secondary).monospacedDigit()
        }
        .font(.ui(size: 12, weight: .medium)).padding(.horizontal, ui(13)).frame(height: ui(28)).glassEffect(.regular, in: .capsule).fixedSize()
    }
}
