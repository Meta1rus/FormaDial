import SwiftUI
import DialKit

struct MainView: View {
    @ObservedObject var model: Workspace
    @LocalState private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 40, height: 40)
                Text("FormaDial").font(.system(size: 21, weight: .bold, design: .rounded)).tracking(-0.4)
                Spacer()
                Button { model.panel = .guide } label: {
                    Label("Форматы", systemImage: "square.grid.2x2")
                }.buttonStyle(ActionStyle())
                Button { model.panel = .license } label: {
                    Label(model.license?.tier.title ?? "Лицензия",
                          systemImage: model.license == nil ? "key" : "checkmark.seal")
                }.buttonStyle(ActionStyle()).help("Управление лицензией")
            }
            .foregroundStyle(Color.ink).padding(.horizontal, 28).padding(.top, 5).padding(.bottom, 20)
            HStack(spacing: 26) {
                FilesView(model: model).frame(minWidth: 430, maxWidth: .infinity)
                OutputView(model: model).frame(minWidth: 382, idealWidth: 414, maxWidth: 490)
                    .layoutPriority(1)
            }
            .padding(.horizontal, 28).padding(.bottom, 24)
            Divider()
            HStack(spacing: 14) {
                Image(systemName: "folder").font(.system(size: 21, weight: .medium))
                    .foregroundStyle(Color.iris)
                    .frame(width: 42, height: 42).background(Color.softIris, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Сохранить в").font(.system(size: 12)).foregroundStyle(Color.muted)
                    Button { model.outputFolder() } label: {
                        HStack(spacing: 7) {
                            Text(model.directory?.lastPathComponent ?? "Папку исходного файла")
                                .lineLimit(1).truncationMode(.middle)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink)
                    }
                    .buttonStyle(.plain)
                    .help(model.directory?.path ?? "Выбрать общую папку для результатов")
                    .disabled(model.locked)
                }
                if model.directory != nil {
                    RoundButton(name: "arrow.uturn.backward", tip: "Снова сохранять рядом с оригиналом") {
                        model.outputFolder(reset: true)
                    }.disabled(model.locked)
                }
                Spacer()
                if model.busy {
                    Button { model.cancel() } label: {
                        Label(model.stopping ? "Останавливаем…" : "Остановить", systemImage: "stop.fill")
                            .frame(minWidth: 186)
                    }.buttonStyle(ActionStyle(large: true)).disabled(model.stopping)
                } else {
                    Button { model.start() } label: {
                        HStack(spacing: 12) {
                            if model.readyToReveal {
                                Label("Показать в Finder", systemImage: "magnifyingglass")
                            } else {
                                Text(model.pending > 1 ? "Конвертировать (\(model.pending))" : "Конвертировать")
                                Image(systemName: "arrow.right")
                            }
                        }.frame(minWidth: 186)
                    }
                    .buttonStyle(ActionStyle(primary: true, large: true))
                    .disabled(model.locked || model.entries.isEmpty)
                    .help("Выполнить  ⌘↩")
                }
            }
            .padding(.horizontal, 28).frame(height: 86).background(.white)
        }
        .background(Color.paper.ignoresSafeArea())
        .frame(minWidth: 920, minHeight: 640)
        .overlay {
            if hovering && !model.locked {
                RoundedRectangle(cornerRadius: 23).fill(Color.iris.opacity(0.08))
                    .strokeBorder(Color.iris, lineWidth: 3).padding(5).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.locked else { return false }
            model.add(urls)
            return true
        } isTargeted: { hovering = $0 }
        .sheet(item: $model.panel) { panel in InfoPanel(model: model, panel: panel) }
        .alert("FormaDial", isPresented: Binding(get: { model.message != nil },
                                                set: { if !$0 { model.message = nil } })) {
            Button("Закрыть") { model.message = nil }
        } message: { Text(model.message ?? "") }
        .preferredColorScheme(.light)
    }
}

struct InfoPanel: View {
    @ObservedObject var model: Workspace
    let panel: Panel

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text(panel == .guide ? "Поддерживаемые форматы" : "Лицензия FormaDial")
                    .font(.system(size: 21, weight: .bold))
                Spacer()
                RoundButton(name: "xmark", tip: "Закрыть") { model.panel = nil }
                    .keyboardShortcut(.cancelAction)
            }
            if panel == .guide {
                Text("Доступные форматы на выходе зависят от исходного файла и установленных программ.")
                    .foregroundStyle(Color.muted)
                ForEach(Family.allCases) { group in
                    HStack(spacing: 12) {
                        Image(systemName: group.symbol).frame(width: 20).foregroundStyle(group.accent)
                        Text(group.rawValue).fontWeight(.semibold).frame(width: 100, alignment: .leading)
                        let list = model.formats.outputs(for: group)
                        Text(list.isEmpty ? "Требуется LibreOffice" : list.joined(separator: "  ·  ").uppercased())
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                HStack(spacing: 15) {
                    indicator("LibreOffice", model.formats.tools.office != nil)
                    indicator("FFmpeg", model.formats.tools.ffmpeg != nil)
                    indicator("cwebp", model.formats.tools.webp != nil)
                }
                Text("Внешние программы определяются при запуске. При смене офисных форматов могут измениться шрифты, макет и анимация. Файлы с несколькими кадрами экспортируются по кадрам. Исходники сохраняются.")
                    .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                Text("⌘O   Файлы      ⇧⌘O   Папка      ← →   Формат      ⌘↩   Старт")
                    .font(.system(size: 13, weight: .semibold))
            } else {
                if let license = model.license {
                    Label(license.tier.title + " · " + license.holder, systemImage: "checkmark.seal.fill")
                        .foregroundStyle(Color.good).font(.system(size: 16, weight: .semibold))
                    Text("Лицензия активна. Подпись проверена на этом Mac.").foregroundStyle(Color.muted)
                } else {
                    Text("Для конвертации нужна платная лицензия. Выберите полученный от правообладателя файл .fdlicense.")
                }
                Divider()
                Text("Личная лицензия").fontWeight(.bold)
                Text("Для собственных задач одного человека вне деятельности организации.")
                Text("Корпоративная лицензия").fontWeight(.bold)
                Text("Для работы сотрудников организации на согласованных условиях.")
                Text("Запрос через GitHub будет публичным. Укажите только тип лицензии, без личных и платёжных данных.")
                    .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Link("Запросить условия ↗", destination: URL(string: "https://github.com/Meta1rus/FormaDial/issues/new")!)
                        .foregroundStyle(Color.iris)
                    Spacer()
                    if model.license?.tier != .owner {
                        Button("Выбрать лицензию") { model.activate() }
                            .buttonStyle(ActionStyle(primary: true)).disabled(model.locked)
                    }
                }
            }
        }
        .padding(26).frame(width: panel == .guide ? 565 : 480)
        .background(Color.paper).foregroundStyle(Color.ink).font(.system(size: 14))
    }

    private func indicator(_ name: String, _ found: Bool) -> some View {
        Label(name, systemImage: found ? "checkmark.circle.fill" : "minus.circle")
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(found ? Color.good : .muted)
    }
}
