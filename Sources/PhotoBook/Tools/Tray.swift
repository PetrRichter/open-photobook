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

    var body: some View {
        let stage = tools.stage, photos = stage.month.flatMap { tools.model.loose[$0] } ?? []
        if !photos.isEmpty {
            HStack(spacing: 10) {
                if tools.isTrayOpen { row(photos, stage).transition(stage.reduceMotion ? .opacity : .scale(scale: 0.15, anchor: .trailing).combined(with: .opacity)) }
                Button { withAnimation(Rail.spring) { tools.isTrayOpen.toggle() } } label: {
                    HStack(spacing: 9) {
                        ZStack {
                            ForEach(Array(photos.prefix(3).enumerated().reversed()), id: \.element.id) { i, photo in
                                SmallPhoto(tools: tools, photo: photo, width: 24, height: 24).clipShape(.rect(cornerRadius: 4)).overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.white, lineWidth: 1.5) }
                                    .rotationEffect(.degrees([0, 9, -9][i]))
                            }
                        }
                        Text("\(photos.count) in Tray").font(.ui(size: 13, weight: .semibold)).monospacedDigit()
                    }
                    .padding(.leading, 12).padding(.trailing, 15).frame(height: ui(46)).contentShape(.capsule)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("Loose photos, \(photos.count)").accessibilityAddTraits(tools.isTrayOpen ? .isSelected : []).help("Loose Photos")
            }
            .padding(.trailing, 18).padding(.bottom, 20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }

    private func row(_ photos: [Photo], _ stage: Stage) -> some View {
        // On one line with the bar in the middle, so that it never lies on the page.
        let height = 36.0, width = photos.map { height * $0.aspect + 6 }.reduce(12, +), room = max(stage.size.width / 2 - 310, 100)
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(photos) { photo in
                    SmallPhoto(tools: tools, photo: photo, width: height * photo.aspect, height: height).heart(tools.model.favourites.contains(photo.id)).clipShape(.rect(cornerRadius: 5))
                        .opacity(held == photo.id ? 0.25 : 1).contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("stage")).onChanged { drag in
                            if held == nil, let spot = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home.isLoose }) { held = photo.id; stage.pickUp(spot, at: drag.location) }
                            if held != nil { stage.moveDrag(to: drag.location) }
                        }.onEnded { _ in held = nil; stage.drop() })
                        .onTapGesture { tools.putOnPage(photo) }
                        .focusable(interactions: .activate).onKeyPress(keys: [.return, .space], phases: .down) { _ in tools.putOnPage(photo); return .handled }
                        .accessibilityElement().accessibilityLabel(photo.day.map { String(localized: "Photo, \($0), in the tray") } ?? String(localized: "Loose photo")).accessibilityValue(tools.model.favourites.contains(photo.id) ? Text("Favourite") : Text(verbatim: "")).accessibilityAddTraits(.isButton).accessibilityAction { tools.putOnPage(photo) }.help("Put on Page")
                }
            }
            .padding(.horizontal, 9)
        }
        .scrollIndicators(.never).frame(width: min(width + 12, room), height: 46)
        .glassEffect(.regular, in: .rect(cornerRadius: 14)).clipShape(.rect(cornerRadius: 14))
    }
}
