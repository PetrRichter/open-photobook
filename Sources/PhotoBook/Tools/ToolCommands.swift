import BookCore
import SwiftUI

/// Everything the tools do, in the menu bar: for the keyboard, and for whoever looks there first.
struct ToolCommands: Commands {
    let model: BookModel, stage: Stage

    var body: some Commands {
        CommandMenu("Page") {
            if let tools = stage.tools as? Tools {
                let page = stage.focused.isClose ? tools.page : nil, isCover = stage.focused.isClose && tools.side != nil, isAny = page != nil || isCover
                ForEach(tools.fields(of: isAny ? stage.focused.page : nil).filter { $0.part != .captions && $0.part != .notes }, id: \.self) { field in
                    Button(field.edit) { tools.type(field) }.keyboardShortcut("t", modifiers: field == tools.fields(of: stage.focused.page).first ? .command : [.command, .shift])
                }
                Button("Edit Caption of Photo") { if let field = tools.caption { tools.type(field) } }.keyboardShortcut("k", modifiers: [.command, .shift]).disabled(!isAny || tools.caption == nil)
                Button("Add Note") { tools.addNote() }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(page == nil)
                Button("Words on Photo") { tools.addWordsOnPhoto() }.keyboardShortcut("t", modifiers: [.command, .option]).disabled(page == nil || stage.focused.photo == nil)
                Button("Duplicate Note") { tools.duplicateNote() }.keyboardShortcut("d").disabled(tools.note == nil)
                Button("Suggest Words") { if tools.open != .text { tools.show(.text) }; if let field = tools.field { tools.suggester.suggest(field) } }.disabled(!isAny || tools.field == .spine)
                Button("Font, Size and Colour") { if tools.open != .text { tools.show(.text) } }.disabled(!isAny)
                Menu("Layout") {
                    if let page {
                        choice(tools, .layout(nil), String(localized: "Automatic"))
                        ForEach(Array(LayoutTemplate.all(for: page.placed.count).enumerated()), id: \.element.id) { i, template in choice(tools, .layout(template), String(localized: "Layout \(i + 1)")) }
                    }
                }
                .disabled(page?.placed.isEmpty ?? true)
                Button("Next Layout") { next(tools, 1) }.keyboardShortcut("l").disabled(page?.placed.isEmpty ?? true)
                Button("Previous Layout") { next(tools, -1) }.keyboardShortcut("l", modifiers: [.command, .shift]).disabled(page?.placed.isEmpty ?? true)
                Menu("Border") { ForEach(Page.Border.allCases, id: \.self) { choice(tools, .border($0), $0.name) } }.disabled(page == nil)
                Menu("Look") { ForEach(Look.allCases, id: \.self) { choice(tools, .look($0), $0.name) } }.disabled(!isAny)
                Picker("Border and Look Apply To", selection: Bindable(tools).scope) {
                    Text(isCover ? "Cover" : "Page").tag(Tools.Scope.page)
                    if !isCover { Text(model.year.own == nil ? "Month" : "Chapter").tag(Tools.Scope.month) }
                    Text("Whole Book").tag(Tools.Scope.book)
                }
                Divider()
                Button("Choose Visible Part of Photo") { tools.startCrop() }.keyboardShortcut("k").disabled(!isAny || stage.focused.photo == nil)
                Button("Take Photo off the Page") { tools.removePhoto() }.disabled(!isAny || stage.focused.photo == nil)
                Menu("Put Photo on Page") {
                    let first = model.year.firstNumber
                    ForEach(Array(model.year.pages.enumerated()).filter { model.year.month(stage.month ?? 0)?.pages.contains($0.element) ?? false }, id: \.element.id) { i, other in
                        Button(other.title.isEmpty ? "Page \(i + first)" : "Page \(i + first): \(other.title)") { if let photo = tools.selectedPhoto?.photo { tools.putOnPage(photo, other.id) } }
                    }
                }
                .disabled(stage.focused.photo == nil || isCover)
                Divider()
                Menu("Cover Design") { ForEach(Cover.Design.allCases, id: \.self) { choice(tools, .design($0), $0.name) } }.disabled(!isCover)
                Button(tools.isCoverOpen ? "Close the Cover" : "Show Spine and Back") { tools.openCover(!tools.isCoverOpen) }.disabled(!isCover)
                Divider()
                Button("Add Empty Page") { tools.addPage() }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(page == nil)
                Button("Move Page Back") { tools.movePage(-1) }.keyboardShortcut("[").disabled(page == nil || !tools.canMovePage(-1))
                Button("Move Page Forward") { tools.movePage(1) }.keyboardShortcut("]").disabled(page == nil || !tools.canMovePage(1))
                Button("Remove Page") { tools.removePage() }.keyboardShortcut(.delete).disabled(page == nil || !tools.canRemovePage || tools.typing != nil || stage.focused.photo != nil)  // in a text, Command-Delete deletes a line
                Divider()
                Toggle("Page Numbers", isOn: Bindable(tools).hasPageNumbers).disabled(!tools.canHavePageNumbers)
            }
        }
    }

    private func choice(_ tools: Tools, _ choice: Choice, _ name: String) -> some View {
        Toggle(name, isOn: Binding(get: { tools.isChosen(choice) }, set: { _ in tools.keep(choice) }))
    }
    private func next(_ tools: Tools, _ step: Int) {
        guard let page = tools.page else { return }
        let all: [LayoutTemplate?] = [nil] + LayoutTemplate.all(for: page.placed.count), now = all.firstIndex { $0?.id == page.template } ?? 0
        tools.keep(.layout(all[(now + step + all.count) % all.count]))
    }
}
