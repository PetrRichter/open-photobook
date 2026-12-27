import BookCore
import SwiftUI

/// The window: the stage from edge to edge, and glass controls over it.
struct Shell: View {
    let model: BookModel, stage: Stage

    var body: some View {
        ZStack {
            StageSurface(stage: stage).ignoresSafeArea()
            if model.access == false { NoAccess() }
            else if model.years == [], model.books.isEmpty { ContentUnavailableView("No Photos Yet", systemImage: "photo.on.rectangle.angled", description: Text("Add photos to Apple Photos, then open Open Photobook again.")) }
            else if model.years != nil {
                stage.placement(for: stage.kind).overlay(stage: stage).ignoresSafeArea()
                ToolsLayer(model: model, stage: stage)
                VStack(spacing: 0) {
                    TopBar(model: model, stage: stage)
                    Spacer()
                    BottomBar(stage: stage)
                }
                .opacity(stage.isQuiet && stage.desk.panel == nil && !stage.shelf.isOpen ? 0 : 1).animation(.easeInOut(duration: stage.isQuiet ? 0.6 : 0.18), value: stage.isQuiet)
                .ignoresSafeArea()
                .transition(.opacity)
                PrintPanel(model: model, stage: stage).ignoresSafeArea()
                NewBookPanel(model: model, stage: stage).ignoresSafeArea()
            } else { ProgressView().controlSize(.small) }
        }
        .animation(.smooth(duration: 0.4), value: model.years)
        .task { await model.start() }
        .shelfQuestions(model, stage.shelf)
        .alert("Open Photobook", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {} message: { Text(model.problem ?? "") }
    }
}

struct StageSurface: NSViewRepresentable {
    let stage: Stage
    func makeNSView(context: Context) -> StageView { stage.view }
    func updateNSView(_ view: StageView, context: Context) {}
}

struct NoAccess: View {
    var body: some View {
        ContentUnavailableView {
            Label("No Access to Your Photos", systemImage: "photo.badge.exclamationmark")
        } description: {
            Text("Allow Open Photobook under Privacy & Security, Photos. Then open it again.")
        } actions: {
            Button("Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!) }.buttonStyle(.glassProminent)
        }
    }
}

struct TopBar: View {
    let model: BookModel, stage: Stage

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if !stage.isHome {
                GlassButton("Back", "chevron.left") { stage.back() }
            }
            if stage.isHome {
                Menu { ShelfMenu(model: model, stage: stage) } label: { title }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).disabled(!model.canChange).accessibilityLabel("Book \(model.year.title)")
            } else { title }
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if model.canUndo || model.canRedo {
                        HStack(spacing: 0) {
                            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo).help("Undo").frame(width: 38)
                            if model.canRedo { Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }.help("Redo").frame(width: 38) }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.primary).font(.system(size: 14, weight: .medium))
                        .frame(height: 36).glassEffect(.regular.interactive(), in: .capsule)
                    }
                    if !model.year.pages.isEmpty, let tools = stage.tools as? Tools { GlassButton("Looks", "paintpalette") { tools.showLooks() } }
                    PrintCheckButton(model: model, stage: stage)
                    if !model.year.pages.isEmpty { PrintButton(model: model, stage: stage) }
                }
            }
        }
        .padding(.leading, 90).padding(.trailing, 18).padding(.top, 12)
        .animation(.smooth(duration: 0.3), value: model.canUndo)
        .animation(.smooth(duration: 0.3), value: model.canRedo)
    }

    /// Changes at once: animating glass costs 5 to 10 ms a frame, and this changes in the middle of flights.
    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(stage.whereabouts.title).font(.system(size: 20, weight: .bold)).monospacedDigit().lineLimit(1).truncationMode(.middle).frame(maxWidth: 420).fixedSize(horizontal: true, vertical: false).layoutPriority(1)
            if !stage.whereabouts.detail.isEmpty { Text(stage.whereabouts.detail).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).lineLimit(1) }
            if stage.isHome { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).baselineOffset(2).accessibilityHidden(true) }
        }
        .padding(.horizontal, 14).frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

struct GlassButton: View {
    let name: String, icon: String, action: () -> Void
    init(_ name: String, _ icon: String, action: @escaping () -> Void) { self.name = name; self.icon = icon; self.action = action }
    var body: some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).contentShape(.circle) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(name).help(name)
    }
}

struct Ring: View {
    let part: Double
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.15), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(part, 0.02)).stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .animation(.linear(duration: 0.2), value: part)
        .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(part.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct BottomBar: View {
    let stage: Stage

    var body: some View {
        VStack(spacing: 10) {
            stage.placement(for: stage.kind).shelf(stage: stage).transition(.opacity)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ViewSwitch(stage: stage)
                    stage.placement(for: stage.kind).controls(stage: stage)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
        .padding(.bottom, 20)
        .animation(.smooth(duration: 0.35), value: stage.kind)
    }
}

struct ViewSwitch: View {
    let stage: Stage
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ViewKind.allCases) { kind in
                let isOn = stage.kind == kind
                Button { stage.show(kind) } label: {
                    Label(kind.name, systemImage: kind.icon).labelStyle(.titleAndIcon)
                        .font(.system(size: 13, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary)
                        .padding(.horizontal, 15).frame(height: 36).contentShape(.capsule)
                        .background { if isOn { Capsule().fill(.primary.opacity(0.09)).matchedGeometryEffect(id: "on", in: space) } }
                }
                .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : []).help("\(kind.name)  ⌘\(kind.rawValue + 1)")
            }
        }
        .padding(5).glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityElement(children: .contain).accessibilityLabel("View")
    }
}

/// Beside the name of a month without pages; while they are being made it shows how far they are, and cancels.
struct MakePages: View {
    let model: BookModel, month: Int, isSmall: Bool
    /// Where no name stands next to it.
    var saysMonth = false
    @State private var isPointed = false

    var body: some View {
        let fill = model.fills[month]
        Button { if fill == nil { model.fill(month) } else { model.cancelFill(month) } } label: {
            HStack(spacing: 5) {
                if let fill {
                    Ring(part: fill.progress).frame(width: 12, height: 12)
                    if !isSmall { Text(fill.text).monospacedDigit(); Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary) }
                } else {
                    Image(systemName: "sparkles")
                    if !isSmall { Text(saysMonth ? "Make pages for \(model.year.name(month))" : "Make pages") }
                }
            }
            .font(.system(size: 12, weight: .semibold)).padding(.horizontal, isSmall ? 6 : 9).frame(height: 22)
            .background { Capsule().fill(.primary.opacity(isPointed ? 0.12 : 0)) }.contentShape(.capsule)
        }
        .buttonStyle(.plain).foregroundStyle(isPointed || fill != nil ? .primary : .secondary).fixedSize().onHover { isPointed = $0 }
        .accessibilityLabel(fill == nil ? "Make pages for \(model.year.name(month))" : "Stop making pages for \(model.year.name(month))").help(fill == nil ? "Make pages for \(model.year.name(month))" : "Stop")
    }
}

extension ViewKind {
    var icon: String { ["square.grid.3x3", "rectangle.grid.1x2", "rectangle.split.2x1", "book"][rawValue] }
}
