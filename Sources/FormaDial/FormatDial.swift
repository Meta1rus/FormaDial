import SwiftUI
import DialKit

private struct ArcBand: Shape {
    let fraction: Double
    func path(in rect: CGRect) -> Path {
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        let r = rect.width * 0.483
        let outer = Angle.degrees(180 * fraction - 1.0)
        let inner = Angle.degrees(180 * fraction - 1.65)
        var path = Path()
        path.addArc(center: middle, radius: r, startAngle: .degrees(-90) - outer,
                    endAngle: .degrees(-90) + outer, clockwise: false)
        path.addArc(center: middle, radius: r * 0.625, startAngle: .degrees(-90) + inner,
                    endAngle: .degrees(-90) - inner, clockwise: true)
        path.closeSubpath()
        return path
    }
}

private struct ScrollSurface: NSViewRepresentable {
    let move: (Int) -> Void
    let press: (Double) -> Void
    let drag: (Double) -> Void
    let end: (Double) -> Void
    func makeNSView(context: Context) -> Input { Input(self) }
    func updateNSView(_ nsView: Input, context: Context) { nsView.actions = self }

    final class Input: NSView {
        var actions: ScrollSurface
        private var accumulation = 0.0
        private var last = 0.0
        private var anchor: Double?
        private var total = 0.0
        private var previous = 0.0
        private var dragging = false
        override var isFlipped: Bool { true }
        init(_ actions: ScrollSurface) {
            self.actions = actions
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func scrollWheel(with event: NSEvent) {
            guard event.momentumPhase.isEmpty else { return }
            if event.timestamp - last > 0.25 { accumulation = 0 }
            last = event.timestamp
            let amount = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ?
                event.scrollingDeltaY : event.scrollingDeltaX
            guard amount != 0 else { return }
            accumulation += amount
            if !event.hasPreciseScrollingDeltas || abs(accumulation) >= 26 {
                actions.move(accumulation < 0 ? 1 : -1)
                accumulation = 0
            }
        }
        private func angle(_ event: NSEvent) -> Double? {
            let p = convert(event.locationInWindow, from: nil)
            let x = p.x - bounds.midX, y = p.y - bounds.midY
            let distance = hypot(x, y)
            guard distance > bounds.width * 0.26, distance < bounds.width * 0.58 else { return nil }
            return Wheel.angle(x: x, y: y)
        }
        override func mouseDown(with event: NSEvent) {
            anchor = angle(event)
            previous = anchor ?? 0
            total = 0
            dragging = false
        }
        override func mouseDragged(with event: NSEvent) {
            guard anchor != nil, let next = angle(event) else { return }
            let delta = next - previous
            total += delta - delta.rounded()
            previous = next
            if abs(total) > 0.009 { dragging = true }
            if dragging { actions.drag(total) }
        }
        override func mouseUp(with event: NSEvent) {
            if let anchor {
                if dragging { actions.end(total) } else { actions.press(anchor) }
            }
            anchor = nil
        }
    }
}

struct FormatDial: View {
    let options: [String]
    let selected: String
    let select: (String) -> Void
    let move: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var spin = 0.0
    @LocalState private var drag = 0.0
    private var current: Int { options.firstIndex(of: selected) ?? 0 }
    private var step: Double { 360 / Double(max(1, options.count)) }
    private var angle: Double { spin + drag * 360 }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(Color(hex: 0x14162B))
                    .shadow(color: .black.opacity(0.36), radius: 16, y: 10)
                Circle().stroke(Color.white.opacity(0.14), lineWidth: 1)
                ForEach(options.indices, id: \.self) { i in
                    let active = current == i
                    let phase = Double(i) * step + angle
                    ArcBand(fraction: 1 / Double(options.count))
                        .fill(active ? Color.sea : Color(hex: 0x333852))
                        .overlay(ArcBand(fraction: 1 / Double(options.count))
                            .stroke(.white.opacity(active ? 0.26 : 0.085), lineWidth: 1))
                        .rotationEffect(.degrees(phase))
                    Text(options[i].uppercased())
                        .font(.system(size: max(12, d * 0.042), weight: active ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(active ? Color.deep : Color(hex: 0xE9EBFC))
                        .rotationEffect(.degrees(-phase))
                        .offset(y: -d * 0.39)
                        .rotationEffect(.degrees(phase))
                }
                Circle().fill(LinearGradient(colors: [Color(hex: 0x292D48), .deep],
                                              startPoint: .top, endPoint: .bottom))
                    .frame(width: d * 0.575, height: d * 0.575)
                    .overlay(Circle().stroke(.white.opacity(0.11)))
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    for i in 0..<72 {
                        let a = Double(i) * .pi / 36
                        let mark = i.isMultiple(of: 6)
                        let r = size.width * 0.267
                        let length: Double = mark ? 6.5 : 3.2
                        var path = Path()
                        path.move(to: CGPoint(x: center.x + sin(a) * r, y: center.y - cos(a) * r))
                        path.addLine(to: CGPoint(x: center.x + sin(a) * (r - length), y: center.y - cos(a) * (r - length)))
                        context.stroke(path, with: .color(mark ? .sea.opacity(0.7) : .white.opacity(0.27)), lineWidth: mark ? 1.6 : 1)
                    }
                }
                VStack(spacing: 3) {
                    Image(systemName: "arrow.down.to.line.compact")
                        .font(.system(size: d * 0.056, weight: .semibold)).foregroundStyle(Color.sea)
                    Text(selected.uppercased())
                        .font(.system(size: d * 0.12, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.72)
                        .frame(width: d * 0.415).lineLimit(1)
                        .foregroundStyle(.white)
                    Text("на выходе").font(.system(size: d * 0.039, weight: .medium)).foregroundStyle(Color.dusk)
                }
                ScrollSurface(move: move, press: { turns in
                    select(options[Wheel.index(turns: turns, startingAt: current, count: options.count)])
                }, drag: { drag = $0 }, end: { turns in
                    animate { drag = 0 }
                    select(options[Wheel.index(turns: -turns, startingAt: current, count: options.count)])
                })
            }
            .frame(width: d, height: d)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .onAppear { spin = -Double(current) * step }
        .onChange(of: current) { old, new in
            animate { spin -= Double(Wheel.offset(old, new, count: options.count)) * step }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Формат на выходе")
        .accessibilityValue(selected.uppercased())
        .accessibilityAdjustableAction { direction in move(direction == .increment ? 1 : -1) }
    }

    private func animate(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.12), action)
    }
}
