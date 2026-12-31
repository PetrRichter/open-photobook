import BookCore
import SwiftUI

/// Everything the tools do, in the menu bar: for the keyboard, and for whoever looks there first.
struct ToolCommands: Commands {
    let model: BookModel, stage: Stage

    var body: some Commands {
        CommandMenu("Page") { Group {
            if let tools = stage.tools as? Tools {
                let page = stage.focused.isClose ? tools.page : nil, isCover = stage.focused.isClose && tools.side != nil, isAny = page != nil || isCover
                // While its month is being made again nothing on the page can be changed.
                let isWaiting = tools.isBeingMade(stage.focused.page), isOff = page == nil || isWaiting, isEmpty = isOff || page?.placed.isEmpty ?? true
                words(tools, on: isAny && !isWaiting ? stage.focused.page : nil)
                Button { if let field = tools.caption { tools.type(field) } } label: { ExtraName(Text("Edit Caption of Photo"), isLocked: tools.hasLockedWords) }.keyboardShortcut("k", modifiers: [.command, .shift]).disabled(!isAny || isWaiting || tools.caption == nil)
                Button { tools.addNote() } label: { ExtraName(Text("Add Note"), isLocked: tools.hasLockedWords) }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(isOff)
                Button { tools.addWordsOnPhoto() } label: { ExtraName(Text("Add Note on Photo"), isLocked: tools.hasLockedWords) }.keyboardShortcut("t", modifiers: [.command, .option]).disabled(isOff || stage.focused.photo == nil)
                Button("Duplicate Note") { tools.duplicateNote() }.keyboardShortcut("d").disabled(tools.note == nil)
                Button("Move Note to Page Before") { tools.moveNote(toPage: -1) }.disabled(!tools.canMoveNote(toPage: -1))
                Button("Move Note to Next Page") { tools.moveNote(toPage: 1) }.disabled(!tools.canMoveNote(toPage: 1))
                Button("Suggest Words") { if tools.open != .text { tools.show(.text) }; if let field = tools.field { tools.suggester.suggest(field) } }.disabled(!isAny || isWaiting || tools.field == .spine)
                Button("Font, Size and Colour") { if tools.open != .text { tools.show(.text) } }.disabled(!isAny)
                Menu("Layout") {
                    if let page {
                        choice(tools, .layout(nil), String(localized: "Automatic"))
                        ForEach(Array(LayoutTemplate.all(for: page.placed.count).enumerated()), id: \.element.id) { i, template in choice(tools, .layout(template), String(localized: "Layout \(i + 1)")) }
                    }
                }
                .disabled(isEmpty)
                counts(tools, page).disabled(isOff || tools.isAcross && page?.placed.isEmpty ?? true)
                Button("Next Layout") { tools.nextLayout(1) }.keyboardShortcut("l").disabled(isEmpty)
                Button("Previous Layout") { tools.nextLayout(-1) }.keyboardShortcut("l", modifiers: [.command, .shift]).disabled(isEmpty)
                Toggle("Across Both Pages", isOn: Binding(get: { tools.isAcross }, set: { tools.setAcross($0) })).disabled(page == nil || !tools.canLayAcross)
                Menu("Border") { ForEach(Page.Border.allCases, id: \.self) { choice(tools, .border($0), $0.name) } }.disabled(isOff || tools.isAcross && tools.scope == .page)  // a photo across both pages has none
                Menu("Look") { ForEach(Look.allCases, id: \.self) { choice(tools, .look($0), $0.name) } }.disabled(!isAny || isWaiting)
                Picker("Changes Apply To", selection: Bindable(tools).scope) {
                    Text(isCover ? "Cover" : "Page").tag(Tools.Scope.page)
                    if !isCover { Text(model.year.own == nil ? "Month" : "Chapter").tag(Tools.Scope.month) }
                    Text("Whole Book").tag(Tools.Scope.book)
                }
                Divider()
                Button("Choose Visible Part of Photo") { tools.startCrop() }.keyboardShortcut("k").disabled(!isAny || isWaiting || stage.focused.photo == nil)
                Button("Replace Photo…") { if tools.open != .photos { tools.show(.photos) } }.disabled(!isAny || stage.focused.photo == nil)
                if let photo = tools.selectedPhoto, photo.home.isLoose, tools.canRemoveFromBook(photo.photo) { Button("Remove from Book") { tools.removeFromBook(photo.photo) } }
                else { Button(isCover ? "Take Photo off the Cover" : "Take Photo off the Page") { tools.removePhoto() }.disabled(!isAny || isWaiting || stage.focused.photo == nil) }
                Menu("Put Photo on Page") {
                    let first = model.year.firstNumber
                    ForEach(Array(model.year.pages.enumerated()).filter { model.year.month(stage.month ?? 0)?.pages.contains($0.element) ?? false }, id: \.element.id) { i, other in
                        Button(other.title.isEmpty ? "Page \(i + first)" : "Page \(i + first): \(other.title)") { tools.movePhoto(to: other.id) }
                    }
                }
                .disabled(stage.focused.photo == nil || isCover)
                movesOfPhoto(tools)
                Divider()
                Menu("Cover Design") { ForEach(Cover.Design.allCases, id: \.self) { choice(tools, .design($0), $0.name) } }.disabled(!isCover)
                Button(tools.isCoverOpen ? "Close the Cover" : "Show Spine and Back") { tools.openCover(!tools.isCoverOpen) }.disabled(!isCover)
                Divider()
                Button("Add Empty Page") { tools.addPage() }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(page == nil ? !tools.canStartPages : isWaiting)
                Button("Move Page Back") { tools.movePage(-1) }.keyboardShortcut("[").disabled(page == nil || !tools.canMovePage(-1)).help("Pages stay in their chapter")
                Button("Move Page Forward") { tools.movePage(1) }.keyboardShortcut("]").disabled(page == nil || !tools.canMovePage(1)).help("Pages stay in their chapter")
                Button("Remove Page") { tools.removePage() }.keyboardShortcut(.delete).disabled(page == nil || !canRemovePage(tools))
                Divider()
                deedsOfSpread(tools)
                Divider()
                Toggle("Page Numbers in the Whole Book", isOn: Bindable(tools).hasPageNumbers).disabled(!tools.canHavePageNumbers)
            }
        }.disabled(stage.bookWaits) }
    }

    /// Title and text. They stay in the menu when there is nothing to type in, like everything else.
    @ViewBuilder private func words(_ tools: Tools, on page: UUID?) -> some View {
        let fields = tools.fields(of: page).filter { $0.part != .captions && $0.part != .notes }
        if fields.isEmpty {
            Button("Edit Title") {}.keyboardShortcut("t").disabled(true)
            Button("Edit Text") {}.keyboardShortcut("t", modifiers: [.command, .shift]).disabled(true)
        }
        ForEach(fields, id: \.self) { field in
            Button(field.edit) { tools.type(field) }.keyboardShortcut("t", modifiers: field == fields.first ? .command : [.command, .shift])
        }
    }
    /// The menu gets Command-Delete before anything else does. In a text, also in a field of the print panel, it deletes a line, and a selected
    /// photo or note goes alone.
    func canRemovePage(_ tools: Tools) -> Bool {
        if stage.bookWaits || tools.typing != nil || tools.note != nil || stage.focused.photo != nil || stage.desk.panel != nil || tools.browser.isTyped { return false }
        return tools.canRemovePage
    }

    private func choice(_ tools: Tools, _ choice: Choice, _ name: String) -> some View {
        Toggle(isOn: Binding(get: { tools.isChosen(choice) }, set: { _ in tools.keep(choice) })) { ExtraName(Text(name), isLocked: tools.isLocked(choice)) }
    }
    /// As many as in the side bar, and no more than there are photos for.
    private func counts(_ tools: Tools, _ page: Page?) -> some View {
        let now = page?.placed.count ?? 0, most = page == nil ? 0 : now + tools.free.count
        return Menu("Photos on This Page") { ForEach(1...max(9, now), id: \.self) { count in choice(tools, .count(count), "\(count)").disabled(count > most) } }
    }
    /// What is otherwise done by dragging.
    @ViewBuilder private func movesOfPhoto(_ tools: Tools) -> some View {
        Button("Move Photo to Page Before") { tools.movePhoto(-1) }.keyboardShortcut("[", modifiers: [.command, .option]).disabled(!tools.canMovePhoto(-1))
        Button("Move Photo to Next Page") { tools.movePhoto(1) }.keyboardShortcut("]", modifiers: [.command, .option]).disabled(!tools.canMovePhoto(1))
        Button("Swap with Photo Before") { tools.swapPhoto(-1) }.keyboardShortcut("[", modifiers: [.command, .control]).disabled(!tools.canSwapPhoto(-1))
        Button("Swap with Next Photo") { tools.swapPhoto(1) }.keyboardShortcut("]", modifiers: [.command, .control]).disabled(!tools.canSwapPhoto(1))
        Button("Put Photo on Cover") { tools.putOnCover() }.disabled(!tools.canPutOnCover)
    }
    @ViewBuilder private func deedsOfSpread(_ tools: Tools) -> some View {
        let isFree = tools.canChangeSpread(tools.openSpread)
        Button("Add Empty Double Page") { tools.addSpread(after: tools.openSpread) }.disabled(!isFree)
        Button("Move Double Page Back") { tools.moveSpread(tools.openSpread, -1) }.keyboardShortcut("[", modifiers: [.command, .shift]).disabled(!tools.canMoveSpread(tools.openSpread, -1)).help("Pages stay in their chapter")
        Button("Move Double Page Forward") { tools.moveSpread(tools.openSpread, 1) }.keyboardShortcut("]", modifiers: [.command, .shift]).disabled(!tools.canMoveSpread(tools.openSpread, 1)).help("Pages stay in their chapter")
        Button("Remove Double Page") { tools.removeSpread(tools.openSpread) }.disabled(!isFree)
    }
}
