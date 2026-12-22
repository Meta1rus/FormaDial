import AppKit
import DialKit
import SwiftUI

@MainActor
final class HaloModel: ObservableObject {
    let selection: QuickSelection
    let formats: [String]
    @Published var hover: Int?
    @Published var held: Bool

    init(_ selection: QuickSelection, held: Bool) {
        self.selection = selection
        self.formats = selection.choices
        self.held = held
    }

    var destination: String? { hover.map { formats[$0] } }
    var caption: String {
        if selection.files.count == 1 { return selection.files[0].lastPathComponent }
        return "Выделено файлов · \(selection.files.count)"
    }
}

struct QuickWheel: View {
    @ObservedObject var model: HaloModel
    let diameter: CGFloat
    let transparency: Int
    var choose: (String?) -> Void

    private var opacity: Double { 1 - Double(transparency) / 100 }

    var body: some View {
        let step = 360 / Double(model.formats.count)
        ZStack {
            // Tint only the material. Text stays opaque over light and dark Finder windows.
            Circle().fill(Color(hex: 0x14162D).opacity(0.13))
                .overlay(Circle().strokeBorder(.white.opacity(0.50), lineWidth: 1.5))
            ForEach(model.formats.indices, id: \.self) { i in
                let selected = model.hover == i
                let degrees = step * Double(i)
                ArcBand(fraction: 1 / Double(model.formats.count))
                    .fill(selected ? Color.sea.opacity(0.91) : Color(hex: 0x1C2445).opacity(opacity))
                    .overlay(ArcBand(fraction: 1 / Double(model.formats.count)).stroke(.white.opacity(0.23)))
                    .rotationEffect(.degrees(degrees))
                    .animation(.easeOut(duration: 0.075), value: selected)
                Text(model.formats[i].uppercased())
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(selected ? Color.deep : .white)
                    .shadow(color: selected ? .clear : .black.opacity(0.65), radius: 2, y: 1)
                    .rotationEffect(.degrees(-degrees))
                    .offset(y: -diameter * 0.392)
                    .rotationEffect(.degrees(degrees))
            }
            Circle().fill(LinearGradient(colors: [Color(hex: 0x202841), Color(hex: 0x0C1126)],
                                           startPoint: .top, endPoint: .bottom).opacity(min(0.95, opacity + 0.1)))
                .frame(width: diameter * 0.579, height: diameter * 0.579)
                .overlay(Circle().stroke(.white.opacity(0.28)))
            VStack(spacing: 7) {
                Text(model.caption)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.87).truncationMode(.middle)
                if let format = model.destination {
                    Text(format.uppercased()).font(.system(size: 33, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.sea)
                    let skipped = model.selection.alreadyIn(format)
                    if skipped > 0 {
                        Text("Уже \(format.uppercased()) · \(skipped)")
                            .foregroundStyle(.white).font(.system(size: 12))
                    } else {
                        Text(model.held ? "Отпустите кнопку" : "Нажмите для выбора")
                            .foregroundStyle(.white).font(.system(size: 12))
                    }
                } else {
                    Image(systemName: model.held ? "arrow.up.right" : "xmark")
                        .font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.sea)
                    Text(model.held ? "Ведите к формату" : "Выберите формат")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    Text(model.held ? "или отпустите" : "В центре — отмена")
                        .font(.system(size: 11)).foregroundStyle(.white)
                }
            }.frame(width: diameter * 0.455).shadow(color: .black.opacity(0.55), radius: 2, y: 1)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard !model.held else { return }
            if case let .active(point) = phase {
                model.hover = Radial.sector(at: point, size: diameter, count: model.formats.count)
            } else {
                model.hover = nil
            }
        }
        .onTapGesture(coordinateSpace: .local) { point in
            guard !model.held else { return }
            let index = Radial.sector(at: point, size: diameter, count: model.formats.count)
            choose(index.map { model.formats[$0] })
        }
    }
}

@MainActor
final class FloatingPanel: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        acceptsMouseMovedEvents = true
    }
    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { false }
}

@MainActor
final class QuickPanel {
    private var window: FloatingPanel?
    private var model: HaloModel?
    private var outsideMonitor: Any?
    private var expiry: Task<Void, Never>?
    var transparency = DialPreferences.defaultTransparency
    private var finish: ((QuickSelection, String) -> Void)?

    static func visibleFrame(at point: CGPoint) -> CGRect {
        (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ??
            CGRect(x: point.x - 200, y: point.y - 200, width: 400, height: 400)
    }

    func show(_ selection: QuickSelection, at point: CGPoint, held: Bool,
              finish: @escaping (QuickSelection, String) -> Void) {
        dismiss()
        let area = Self.visibleFrame(at: point).insetBy(dx: 6, dy: 6)
        let frame = Radial.frame(around: point, visible: area)
        let panel = FloatingPanel(frame: frame)
        panel.ignoresMouseEvents = held
        let model = HaloModel(selection, held: held)
        let view = QuickWheel(model: model, diameter: frame.width, transparency: transparency) { [weak self] format in
            self?.resolve(format)
        }
        panel.contentView = NSHostingView(rootView: view)
        panel.setFrame(frame, display: true)
        self.finish = finish
        self.model = model
        window = panel
        panel.orderFrontRegardless()
        if !held { waitForClick() }
    }

    func track(at point: CGPoint) {
        guard let frame = window?.frame, let model else { return }
        let local = CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
        let next = Radial.sector(at: local, size: frame.width, count: model.formats.count)
        if next != model.hover { model.hover = next }
    }

    func release(at point: CGPoint, moved: Bool) {
        guard let model, model.held else { return }
        if moved {
            track(at: point)
            resolve(model.destination)
        } else {
            waitForClick()
        }
    }

    private func waitForClick() {
        model?.held = false
        model?.hover = nil
        window?.ignoresMouseEvents = false
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] _ in self?.dismiss()
        }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            self?.dismiss()
        }
    }

    private func resolve(_ format: String?) {
        let action = finish, source = model?.selection
        dismiss()
        if let source, let format { action?(source, format) }
    }

    func dismiss() {
        expiry?.cancel()
        expiry = nil
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = nil
        window?.orderOut(nil)
        window = nil
        model = nil
        finish = nil
    }
}
