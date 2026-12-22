import SwiftUI
import DialKit

struct SettingsView: View {
    @LocalState private var delayText: String
    @LocalState private var delay: Double
    @LocalState private var transparency: Int
    @StateObject private var preview: HaloModel
    let finish: (DialPreferences?) -> Void

    init(settings: DialPreferences, finish: @escaping (DialPreferences?) -> Void) {
        self.finish = finish
        _delayText = LocalState(initialValue: settings.seconds)
        _delay = LocalState(initialValue: settings.delay)
        _transparency = LocalState(initialValue: settings.transparency)
        let example = try! QuickSelection([URL(fileURLWithPath: "/Фото.png"), URL(fileURLWithPath: "/Снимок.jpg")])
        let preview = HaloModel(example, held: true)
        preview.hover = example.choices.firstIndex(of: "jpg")
        _preview = StateObject(wrappedValue: preview)
    }

    private func adjust(_ value: Double) {
        let settings = DialPreferences(delay: value)
        delay = settings.delay
        delayText = settings.seconds
    }

    private var validTime: Double? { DialPreferences.parseDelay(delayText) }

    var body: some View {
        VStack(spacing: 21) {
            HStack(alignment: .center, spacing: 22) {
                ZStack {
                    LinearGradient(colors: [Color(hex: 0xD5DEF7), Color(hex: 0x83CABE), Color(hex: 0x7867E7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle().fill(Color.white.opacity(0.65)).frame(width: 103).offset(x: -57, y: -58)
                    Circle().fill(Color(hex: 0xFA9967)).frame(width: 130).offset(x: 55, y: 58)
                    QuickWheel(model: preview, diameter: Radial.diameter, transparency: transparency, choose: { _ in })
                        .scaleEffect(0.64).frame(width: 218, height: 218).allowsHitTesting(false)
                }
                .frame(width: 232, height: 238).clipShape(RoundedRectangle(cornerRadius: 19))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text("Время удержания").fontWeight(.semibold)
                        Spacer()
                        TextField("0,3", text: $delayText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 58).multilineTextAlignment(.center)
                            .onChange(of: delayText) { _, value in
                                if let parsed = DialPreferences.parseDelay(value) { delay = parsed }
                            }
                            .accessibilityLabel("Время в секундах")
                        Text("с")
                        Stepper("Время", onIncrement: { adjust(delay + 0.01) },
                                onDecrement: { adjust(delay - 0.01) }).labelsHidden()
                    }
                    Slider(value: Binding(get: { delay }, set: adjust), in: DialPreferences.delayRange, step: 0.01)
                        .accessibilityLabel("Время удержания")
                    Text(validTime == nil ? "Введите время от 0,1 до 3 секунд." : "От 0,1 до 3 секунд с шагом 0,01 с.")
                        .font(.system(size: 12)).foregroundStyle(validTime == nil ? Color.red : Color.muted)
                    Divider().padding(.vertical, 7)
                    HStack {
                        Text("Прозрачность круга").fontWeight(.semibold)
                        Spacer()
                        Text("\(transparency) %").monospacedDigit()
                    }
                    Slider(value: Binding(get: { Double(transparency) }, set: { transparency = Int($0.rounded()) }),
                           in: Double(DialPreferences.transparencyRange.lowerBound)...Double(DialPreferences.transparencyRange.upperBound), step: 1)
                        .accessibilityLabel("Прозрачность круга")
                    Text("Подписи остаются непрозрачными.")
                        .font(.system(size: 12)).foregroundStyle(Color.muted)
                }.frame(width: 280)
            }
            HStack {
                Button("По умолчанию") {
                    adjust(DialPreferences.defaultDelay)
                    transparency = DialPreferences.defaultTransparency
                }.buttonStyle(.plain).foregroundStyle(Color.iris)
                Spacer()
                Button("Отмена") { finish(nil) }.buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
                Button("Сохранить") {
                    if let time = validTime { finish(DialPreferences(delay: time, transparency: transparency)) }
                }.buttonStyle(ActionStyle(primary: true)).disabled(validTime == nil).keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 14)).padding(24)
        .foregroundStyle(Color.ink).tint(.iris)
        .background(Color.paper.ignoresSafeArea()).preferredColorScheme(.light)
    }
}
