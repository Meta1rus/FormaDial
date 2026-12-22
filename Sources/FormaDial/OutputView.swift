import SwiftUI
import DialKit

struct OutputView: View {
    @ObservedObject var model: Workspace

    private var hint: String {
        switch (model.family, model.target) {
        case (.pdf, "txt"): "Текстовый слой без распознавания сканов"
        case (.pdf, _): "Каждая страница в отдельном файле"
        case (.video, "m4a"): "Извлечь аудиодорожку без видео"
        case (.sheet, "csv"), (.sheet, "tsv"): "Только первый лист без оформления"
        case (.document, "txt"): "Обычный текст без оформления"
        case (.image, "pdf"): "Каждый кадр на своей странице"
        case (_, "pdf"): "Сохранить расположение элементов"
        case (.image, "gif"): "До 256 цветов на изображение"
        case (.audio, "wav"), (.audio, "aiff"), (.audio, "caf"): "Звук без сжатия, 16 бит"
        case (.audio, "flac"): "Сжатие звука без потерь"
        case (.slides, "pps"), (.slides, "ppsx"): "Показ слайдов PowerPoint"
        default: "Нажмите на сектор или прокрутите колесо"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Формат").font(.system(size: 21, weight: .bold))
                Spacer()
                if let entry = model.entry {
                    Label(entry.source.pathExtension.uppercased(), systemImage: entry.family.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.sea)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Color.sea.opacity(0.11), in: Capsule())
                } else {
                    Menu {
                        ForEach(Family.allCases) { group in
                            Button { model.example = group } label: { Label(group.rawValue, systemImage: group.symbol) }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: model.family.symbol)
                            Text(model.family.rawValue)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).frame(height: 32)
                        .foregroundStyle(.white).background(.white.opacity(0.12), in: Capsule())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .environment(\.colorScheme, .dark)
                        .help("Выбрать группу форматов до добавления файла")
                }
            }
            .frame(height: 34)
            if model.choices.isEmpty {
                Spacer()
                Image(systemName: "square.and.arrow.down").font(.system(size: 32))
                Text("Для этой группы нужен LibreOffice").multilineTextAlignment(.center)
                Button("Подробнее") { model.panel = .guide }.buttonStyle(ActionStyle())
                Spacer()
            } else {
                FormatDial(options: model.choices, selected: model.target, select: { model.choose($0) }, move: model.step)
                    .id(model.choices)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(!model.locked)
                HStack(spacing: 5) {
                    RoundButton(name: "chevron.left", tip: "Предыдущий формат  ←", dark: true) { model.step(-1) }
                    Text(hint).font(.system(size: 12, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.dusk).frame(maxWidth: .infinity)
                    RoundButton(name: "chevron.right", tip: "Следующий формат  →", dark: true) { model.step(1) }
                }
                .frame(height: 32)
                if model.hasQuality {
                    HStack(spacing: 6) {
                        ForEach(Quality.allCases, id: \.self) { value in
                            Button { model.choose(model.target, quality: value) } label: {
                                Text(value.rawValue)
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(maxWidth: .infinity).frame(height: 31)
                                    .foregroundStyle(value == model.quality ? .white : Color.dusk)
                                    .background(value == model.quality ? Color(hex: 0x464C6D) : .clear,
                                                in: RoundedRectangle(cornerRadius: 9))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(4).background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Качество")
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                        Text("Стандартные параметры " + model.target.uppercased())
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.dusk)
                    .frame(height: 39)
                }
            }
        }
        .disabled(model.locked)
        .padding(22)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(hex: 0x292D4D), .deep],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 26))
    }
}
