import BookCore
import SwiftUI

/// The question how many pages a month or the whole book shall have. It also comes before pages are made again, because those there are go.
@MainActor @Observable final class PageWish {
    enum Target: Hashable { case month(Int), book }
    /// Another question in place of an open one comes without a move.
    private(set) var target: Target? { didSet { door.set(target, (target == nil) == (oldValue == nil) ? nil : .smooth(duration: 0.22)) } }
    /// What the window shows of it.
    let door = Doorway<Target>()
    var isOpen: Bool { target != nil }
    /// nil makes as many as the photos need.
    var length: Int?
    /// About what comes of it; nil until it is counted.
    private(set) var likely: Likely?
    /// The number `likely` was counted for: while the next one is being typed they are not the same.
    private(set) var counted: Int?
    /// What would come without a wish.
    private(set) var usual: Likely?
    @ObservationIgnored private var sources: [Int: [Source]] = [:]
    /// Counts how often it was asked, so that no late answer belongs to another question.
    private(set) var number = 0
    @ObservationIgnored private unowned let stage: Stage
    private var model: BookModel { stage.model }

    init(_ stage: Stage) { self.stage = stage }

    func can(_ target: Target) -> Bool {
        switch target {
        case .month(let month): model.canFill(month)
        case .book: model.canChange && !model.fillable.isEmpty && !model.year.unreadable.contains(.cover)
        }
    }
    /// `length` is a number to begin with; without one it is the wish from the last time.
    func ask(_ new: Target, length: Int? = nil) {
        guard can(new) else { return }
        stage.tools?.finish(); (stage.tools as? Tools)?.endCloser(); stage.desk.close()
        let last = switch new { case .month(let month): model.year.month(month)?.length; case .book: model.year.cover.length }
        self.length = length ?? last
        likely = nil; counted = nil; usual = nil; sources = [:]; number += 1
        target = new
    }
    func close() { if isOpen { target = nil } }

    /// The pages there are go.
    var isAgain: Bool {
        switch target {
        case .month(let month): model.year.month(month)?.pages.isEmpty == false
        case .book: !model.year.pages.isEmpty
        case nil: false
        }
    }
    private var months: [Int] { switch target { case .month(let month): [month]; case .book: model.fillable; case nil: [] } }
    /// All pages the book will have; nil until it is counted.
    var whole: Int? {
        let new = Set(months)
        return likely.map { likely in model.year.months.filter { !new.contains($0.month) }.map { yearPages([$0]).count }.reduce(likely.pages, +) }
    }

    /// The photos that will wait in the tray; `isMore`: beside those that lie there now.
    var waiting: (count: Int, isMore: Bool)? { likely.flatMap { $0.left > 0 ? model.waiting($0.left, of: months) : nil } }

    struct Question: Equatable { let number: Int, length: Int? }
    var question: Question { Question(number: number, length: length) }
    /// Runs again for every number that is typed; what is out of date by then is cancelled.
    func count() async {
        guard let target else { return }
        let asked = number, months = months, isWhole = target == .book, length = length
        if usual == nil {
            let found = await model.listed(months)
            if Task.isCancelled || asked != number { return }
            sources = found
            let new = await model.likely(found, length: nil, isWhole: isWhole)
            if Task.isCancelled || asked != number { return }
            usual = new
        } else { try? await Task.sleep(for: .milliseconds(150)) }
        if Task.isCancelled || asked != number { return }
        let new = length == nil ? usual : await model.likely(sources, length: length, isWhole: isWhole)
        if !Task.isCancelled, asked == number { likely = new; counted = length }
    }

    func make() {
        guard let target, can(target) else { return }
        let length = length
        close()
        switch target {
        case .month(let month): model.fill(month, length: length)
        case .book: model.fillAll(length: length)
        }
    }
}

/// In the middle of the window, like the offer. What lies under it waits.
struct PageWishPanel: View {
    let model: BookModel, stage: Stage

    var body: some View {
        let wish = stage.wish
        ZStack {
            if let target = wish.door.shown {
                Button { wish.close() } label: { Color.black.opacity(0.22).contentShape(.rect) }.buttonStyle(.plain).focusable(false).accessibilityHidden(true)
                    .through(wish.door).id(wish.door.openings).transition(.opacity)
                PageQuestion(model: model, stage: stage, target: target, isAgain: wish.isAgain).through(wish.door).id(wish.number)
                    .transition(stage.reduceMotion ? .opacity : .scale(scale: 0.95).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // While it fades out it still lies over the whole window, and took the next click for itself.
        .allowsHitTesting(wish.isOpen)
    }
}

private struct PageQuestion: View {
    let model: BookModel, stage: Stage, target: PageWish.Target, isAgain: Bool
    @FocusState private var hasKeys: Bool

    var body: some View {
        @Bindable var wish = stage.wish
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(isAgain ? "Make the Pages Again?" : "How Many Pages?").font(.ui(size: 18, weight: .bold)).accessibilityAddTraits(.isHeader)
                words.font(.ui(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            LengthPicker(length: $wish.length, usual: wish.usual?.pages) { wish.make() }
            result
            HStack(spacing: 8) {
                Button { wish.close() } label: { Text("Cancel").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false, height: 36))
                Button { wish.make() } label: { Text(isAgain ? "Make Pages Again" : "Make Pages").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: true, height: 36)).disabled(!wish.can(target))
            }
        }
        .padding(22).frame(width: ui(400)).glassEffect(.regular, in: .rect(cornerRadius: 28))
        .focusable().focusEffectDisabled().focused($hasKeys)
        .onKeyPress(.return) { wish.make(); return .handled }
        .onExitCommand { wish.close() }
        .onAppear { hasKeys = true }
        .onDisappear { stage.takeKeysBack() }
        .task(id: wish.question) { await wish.count() }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }

    private var words: Text {
        switch target {
        case .month(let month):
            isAgain ? Text("New pages take the place of those of “\(model.year.name(month))”: their titles, captions, notes and layouts go. Photos in the tray stay there. “Bring Back the Pages from Before” in the same menu returns everything.") : Text(model.year.name(month))
        case .book:
            isAgain ? Text("New pages take the place of all pages of the book: their titles, captions, notes and layouts go. Undo brings everything back, and the book as it is now stays under Versions.") : Text("For the whole book")
        }
    }

    /// Four lines at most, with one about the printer while none is chosen, and always the first and the last, so that little jumps while it is counted.
    private var result: some View {
        let wish = stage.wish, likely = wish.likely, isMonth = target != .book, range = stage.desk.format.ownPages
        let isOut = wish.whole.map { !range.contains($0) } ?? false
        return VStack(alignment: .leading, spacing: 4) {
            Text(summary(likely)).font(.ui(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            if let waiting = wish.waiting { Text(inTray(waiting.count, isMore: waiting.isMore)).foregroundStyle(.secondary) }
            if isMonth, let whole = wish.whole { Text("The whole book: about \(whole) pages").foregroundStyle(.secondary) }
            Text(counts).fontWeight(isOut ? .semibold : .regular).foregroundStyle(isOut ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            // Nobody chose this printer, so it says why its name stands here.
            if stage.desk.lacksPrinter { Text("Until you choose a printer, the pages are counted and the files made the way Saal needs them.").font(.ui(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.ui(size: 12)).monospacedDigit().accessibilityElement(children: .combine)
    }
    private func inTray(_ count: Int, isMore: Bool) -> LocalizedStringKey {
        if isMore { return "About \(count) more photos will wait in the tray" }
        return "About \(count) photos will wait in the tray"
    }
    /// As in the print check.
    private var counts: LocalizedStringKey {
        let format = stage.desk.format, printer = format.product.printer, step = format.product.step, least = format.ownPages.lowerBound, most = format.ownPages.upperBound
        return step > 2 ? "For \(printer): \(least), \(least + step), \(least + 2 * step) … to \(most) pages" : "For \(printer): \(least) to \(most) pages"
    }
    private func summary(_ likely: Likely?) -> LocalizedStringKey {
        guard let likely else { return "Looking at photos…" }
        if let length = stage.wish.counted {
            if likely.pages < length { return "There are only photos for about \(likely.pages) pages" }
            // Every month and every trip has pages of its own, and favourites stay. An odd number is made even without a word.
            if likely.pages > length + length % 2 { return "It takes at least about \(likely.pages) pages" }
        }
        return "About \(likely.pages) pages"
    }
}

/// How many pages: as many as the photos need, or a number.
struct LengthPicker: View {
    @Binding var length: Int?
    /// About how many there are without a wish; nil until it is counted.
    let usual: Int?
    /// Return in the field.
    let submit: () -> Void
    @State private var text = ""
    /// More than any printer binds.
    private static let most = 2000

    var body: some View {
        HStack(spacing: 8) {
            Text("Number of Pages").font(.ui(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button { length = nil } label: {
                Text("Automatic").font(.ui(size: 13, weight: length == nil ? .semibold : .medium)).foregroundStyle(length == nil ? .primary : .secondary).fixedSize()
                    .padding(.horizontal, ui(12)).frame(height: ui(30)).background { if length == nil { Ground(Capsule(), 0.09) } }.contentShape(.capsule)
            }
            .buttonStyle(.plain).pointed(Capsule(), unless: length == nil).accessibilityAddTraits(length == nil ? .isSelected : []).help("As many pages as the photos need")
            HStack(spacing: 0) {
                step("Fewer Pages", "minus", -2)
                TextField("Number of Pages", text: $text, prompt: Text(verbatim: usual.map(String.init) ?? "–")).labelsHidden()
                    .textFieldStyle(.plain).font(.ui(size: 14, weight: .semibold)).monospacedDigit().multilineTextAlignment(.center).frame(width: ui(48)).onSubmit(submit)
                step("More Pages", "plus", 2)
            }
            .background { Ground(Capsule(), 0.06) }
        }
        .onChange(of: length, initial: true) { if Int(text) != length { text = length.map(String.init) ?? "" } }
        .onChange(of: text) {
            let digits = String(text.filter(\.isNumber).prefix(4)), typed = Int(digits).flatMap { $0 > 0 ? min($0, Self.most) : nil }
            if digits != text { text = digits }
            if typed != length { length = typed }
        }
    }
    private func step(_ name: LocalizedStringKey, _ icon: String, _ by: Int) -> some View {
        Button {
            let now = length ?? usual ?? 0
            length = min(max(now + by - (now + by) % 2, 2), Self.most)
        } label: { Image(systemName: icon).font(.ui(size: 12, weight: .semibold)).frame(width: ui(30), height: ui(30)).contentShape(.rect) }
            .buttonStyle(.plain).pointed(Circle()).buttonRepeatBehavior(.enabled).disabled(length == nil && usual == nil).accessibilityLabel(name).help(name)
    }
}
