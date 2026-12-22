import SwiftUI
import DialKit

private struct FileTile: View {
    let title: String
    let icon: String
    let colors: [Color]
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .medium))
            Text(title).font(.system(size: 12, weight: .bold, design: .rounded)).tracking(1)
        }
        .foregroundStyle(.white)
        .frame(width: 84, height: 104)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.52), lineWidth: 1.4))
        .shadow(color: colors[1].opacity(0.25), radius: 11, x: 1, y: 8)
    }
}

private struct FileArt: View {
    var body: some View {
        ZStack {
            FileTile(title: "DOCX", icon: "text.alignleft", colors: [Color(hex: 0x60D6C1), Color(hex: 0x10987D)])
                .rotationEffect(.degrees(-19)).offset(x: -70, y: 9)
            FileTile(title: "MP4", icon: "play.rectangle", colors: [Color(hex: 0xFFA36E), Color(hex: 0xF66552)])
                .rotationEffect(.degrees(18)).offset(x: 70, y: 9)
            FileTile(title: "JPG", icon: "photo", colors: [Color(hex: 0x998AFB), .iris]).offset(y: -5)
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 17, weight: .bold)).foregroundStyle(Color.iris)
                .frame(width: 40, height: 40).background(.white, in: Circle())
                .shadow(color: .ink.opacity(0.15), radius: 6, y: 2)
                .offset(x: 35, y: 40)
        }
        .frame(width: 252, height: 142)
        .accessibilityHidden(true)
    }
}

struct FilesView: View {
    @ObservedObject var model: Workspace

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 9) {
                Text("Файлы").font(.system(size: 22, weight: .bold))
                if !model.entries.isEmpty {
                    Text("\(model.entries.count)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.iris).padding(.horizontal, 9).frame(height: 23)
                        .background(Color.softIris, in: Capsule())
                }
                Spacer()
                if !model.entries.isEmpty {
                    Button("Очистить") { model.remove() }
                        .buttonStyle(.plain).foregroundStyle(Color.muted).help("Убрать все файлы из очереди")
                    Menu {
                        Button("Файлы…") { model.openFiles() }
                        Button("Папку…") { model.openFiles(folders: true) }
                    } label: {
                        Label("Добавить", systemImage: "plus").foregroundStyle(Color.iris)
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(Color.softIris, in: RoundedRectangle(cornerRadius: 10))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                } else {
                    Label("Локальная обработка", systemImage: "lock")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
                }
            }
            .frame(height: 34)
            .disabled(model.locked)

            if model.entries.isEmpty {
                VStack(spacing: 0) {
                    Spacer()
                    FileArt().padding(.bottom, 19)
                    Text("Перетащите файлы сюда")
                        .font(.system(size: 21, weight: .bold))
                    Text("Можно добавить сразу несколько форматов")
                        .font(.system(size: 14)).foregroundStyle(Color.muted).padding(.top, 8)
                    HStack(spacing: 14) {
                        Button { model.openFiles() } label: {
                            Label("Выбрать файлы", systemImage: "plus")
                        }.buttonStyle(ActionStyle(primary: true, large: true)).help("Добавить файлы  ⌘O")
                        Button { model.openFiles(folders: true) } label: {
                            Label("Папка", systemImage: "folder")
                        }.buttonStyle(ActionStyle(large: true)).help("Добавить папку с вложенными файлами  ⇧⌘O")
                    }
                    .disabled(model.locked)
                    .padding(.top, 26)
                    Spacer()
                    if model.scan {
                        ProgressView().controlSize(.small).padding(.bottom, 21)
                    } else {
                        Text("Фото, документы, презентации, таблицы, видео и аудио")
                            .font(.system(size: 12)).foregroundStyle(Color.muted).padding(.bottom, 21)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(0.70), in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color(hex: 0xC6C9E4),
                              style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 6])))
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(model.entries) { item in
                                QueueRow(model: model, item: item).id(item.id)
                            }
                        }.padding(2)
                    }
                    .onChange(of: model.selected) { _, value in
                        if let value { reader.scrollTo(value) }
                    }
                }
                HStack {
                    if model.scan {
                        ProgressView().controlSize(.small)
                        Text("Добавление файлов…")
                    } else if model.busy {
                        ProgressView().controlSize(.small)
                        Text(model.stopping ? "Останавливаем…" : "Обработка \(model.counter)")
                    } else {
                        Text("Готово \(model.completed.count) из \(model.entries.count)")
                    }
                    Spacer()
                    if model.compatible > 0 && !model.busy {
                        Button("Применить \(model.target.uppercased()) ещё к \(model.compatible)") {
                            model.applyToOthers()
                        }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Color.iris)
                            .disabled(model.locked)
                            .help("Применить формат и качество ко всем совместимым файлам в очереди")
                    }
                }
                .font(.system(size: 13)).foregroundStyle(Color.muted)
            }
        }
        .foregroundStyle(Color.ink)
    }
}

private struct QueueRow: View {
    @ObservedObject var model: Workspace
    let item: QueueEntry

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.family.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(item.family.accent).frame(width: 44, height: 48)
                .background(item.family.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Text(item.source.lastPathComponent).font(.system(size: 14, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle).help(item.source.path)
                HStack(spacing: 7) {
                    Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                    Circle().frame(width: 3, height: 3)
                    Text(item.source.pathExtension.uppercased())
                    Image(systemName: "arrow.right")
                    Text(item.target.uppercased()).fontWeight(.bold).foregroundStyle(Color.iris)
                }.font(.system(size: 12)).foregroundStyle(Color.muted)
                switch item.status {
                case .working:
                    if model.progress > 0 {
                        ProgressView(value: model.progress).tint(.iris)
                    } else {
                        ProgressView().progressViewStyle(.linear).tint(.iris)
                    }
                case .complete(let url):
                    Text("Готово · " + url.lastPathComponent)
                        .foregroundStyle(Color.good).lineLimit(1).truncationMode(.middle).help(url.path)
                case .failed(let reason):
                    Text(reason).foregroundStyle(Color.red).fixedSize(horizontal: false, vertical: true)
                case .ready: EmptyView()
                }
            }
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            if let url = item.result {
                RoundButton(name: "magnifyingglass", tip: "Показать результат в Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
            if !model.locked {
                RoundButton(name: "xmark", tip: "Убрать из очереди") { model.remove(item.id) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 13)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(model.selected == item.id ? Color.iris : Color.line, lineWidth: model.selected == item.id ? 1.8 : 1))
        .contentShape(Rectangle())
        .onTapGesture { model.selected = item.id }
        .contextMenu {
            Button("Показать оригинал в Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.source]) }
            if let result = item.result {
                Button("Открыть результат") { NSWorkspace.shared.open(result) }
                Button("Показать результат в Finder") { NSWorkspace.shared.activateFileViewerSelecting([result]) }
            }
            Button("Убрать из очереди") { model.remove(item.id) }.disabled(model.locked)
        }
    }
}
