import AppKit
import BookCore
import SwiftUI

extension ViewKind {
    /// Views that do not show a month's loose photos themselves get the tray.
    var hasTray: Bool { self == .book }
}

/// The month's loose photos: a small pile in the corner that opens into a row. A photo is dragged onto the page, or clicked there.
struct LooseTray: View {
    let tools: Tools
    @State private var held: String?
    /// How wide the button is, and how wide with its words.
    @State private var width = 0.0
    @State private var whole = 0.0
    private static let edge = 18.0, gap = 10.0

    var body: some View {
        let stage = tools.stage, photos = stage.month.flatMap { tools.model.loose[$0] } ?? []
        if !photos.isEmpty {
            // From the bar in the middle to the edge of the window, with some air. The words go before anything overlaps.
            let space = (stage.size.width - stage.barWidth) / 2 - Self.edge - 12, isShort = whole > space || tools.isTrayOpen && space - whole - Self.gap < 90
            HStack(spacing: Self.gap) {
                if tools.isTrayOpen { row(photos, stage, room: max(space - width - Self.gap, 50)).transition(stage.reduceMotion ? .opacity : .scale(scale: 0.15, anchor: .trailing).combined(with: .opacity)) }
                Button { withAnimation(stage.barSpring) { tools.isTrayOpen.toggle() } } label: {
                    pile(photos, isShort: isShort).contentShape(.capsule)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { width = $0 }
                .background { pile(photos, isShort: false).fixedSize().onGeometryChange(for: Double.self) { Double($0.size.width) } action: { whole = $0 }.hidden() }
                .accessibilityLabel("\(photos.count) in Tray").accessibilityAddTraits(tools.isTrayOpen ? .isSelected : []).help("Photos that are on no page. They are not printed.")
            }
            .padding(.trailing, Self.edge).padding(.bottom, 20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }

    private func pile(_ photos: [Photo], isShort: Bool) -> some View {
        HStack(spacing: 9) {
            ZStack {
                ForEach(Array(photos.prefix(3).enumerated().reversed()), id: \.element.id) { i, photo in
                    SmallPhoto(tools: tools, photo: photo, width: 24, height: 24).clipShape(.rect(cornerRadius: 4)).overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.white, lineWidth: 1.5) }
                        .rotationEffect(.degrees([0, 9, -9][i]))
                }
            }
            Group { if isShort { Text(verbatim: "\(photos.count)") } else { Text("\(photos.count) in Tray") } }.font(.ui(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1)
        }
        .padding(.leading, 12).padding(.trailing, 15).frame(height: ui(46))
    }

    @ViewBuilder private func deeds(_ photo: Photo) -> some View {
        Button("Put on Page", systemImage: "plus") { tools.putOnPage(photo) }
        Button("Look Closer", systemImage: "plus.magnifyingglass") { tools.lookCloser(at: photo) }
        if tools.canRemoveFromBook(photo) { Button("Remove from Book", systemImage: "trash") { tools.removeFromBook(photo) } }
    }

    private func row(_ photos: [Photo], _ stage: Stage, room: Double) -> some View {
        // On one line with the bar in the middle, so that it never lies on the page nor on the strip of pages.
        // A scroll bar that takes room of its own (a mouse, or the setting) gets it from the photos; if they fit when they are a little smaller, there is none.
        let whole = 46.0, count = Double(photos.count), shapes: Double = photos.map(\.aspect).reduce(0, +)
        let fitting: Double = (room - 24 - 6 * count) / max(shapes, 0.01), takesRoom = NSScroller.preferredScrollerStyle == .legacy
        let isLong = fitting < (takesRoom ? 25 : 36), bar: Double = isLong && takesRoom ? Rail.scroller : 0
        let height: Double = takesRoom ? clamp(fitting, 25, 36) : 36, width: Double = shapes * height + 6 * count + 12
        let papers = Set(stage.month.flatMap { tools.model.year.month($0)?.leftOut?.useful } ?? [])
        let row = ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(photos) { photo in
                    let isFavourite = tools.model.favourites.contains(photo.id), isPaper = !isFavourite && papers.contains(photo.id)
                    let name: String = tools.model.day(of: photo).map { String(localized: "Photo, \($0), in the tray") } ?? String(localized: "Photo in the tray")
                    let mark: Text = isFavourite ? Text("Favourite") : isPaper ? Text("Receipt or document") : Text(verbatim: "")
                    SmallPhoto(tools: tools, photo: photo, width: height * photo.aspect, height: height).heart(isFavourite).paper(isPaper).clipShape(.rect(cornerRadius: 5))
                        .opacity(held == photo.id ? 0.25 : 1).contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("stage")).onChanged { drag in
                            if held == nil, let spot = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home.isLoose }) { held = photo.id; stage.pickUp(spot, at: drag.location) }
                            if held != nil { stage.moveDrag(to: drag.location) }
                        }.onEnded { _ in held = nil; stage.drop() })
                        .onTapGesture { tools.putOnPage(photo) }
                        .contextMenu { deeds(photo) }
                        .focusable(interactions: .activate).onKeyPress(keys: [.return, .space], phases: .down) { _ in tools.putOnPage(photo); return .handled }
                        .accessibilityElement().accessibilityLabel(name).accessibilityValue(mark).accessibilityAddTraits(.isButton).accessibilityAction { tools.putOnPage(photo) }.help(isPaper ? Text("Receipt or document") : Text("Put on Page"))
                }
            }
            .padding(.horizontal, 9).frame(height: whole - bar)
        }
        .scrollIndicators(isLong ? .automatic : .never).frame(width: min(width + 12, room), height: whole)
        // A long row opens at the photos taken with those on the open pages.
        return ScrollViewReader { scroll in
            row.onChange(of: stage.focused.spread, initial: true) {
                let spread = stage.year.spreads.first { $0.id == stage.focused.spread }
                if isLong, let near = spread?.nearest(1, of: photos).first { scroll.scrollTo(near, anchor: .center) }
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 14)).clipShape(.rect(cornerRadius: 14))
    }
}
