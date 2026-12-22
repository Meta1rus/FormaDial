import AppKit
import DialKit
import SwiftUI

private struct Notice: View {
    let title: String
    let detail: String
    let busy: Bool
    let error: Bool
    let actionTitle: String?
    let action: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if busy {
                ProgressView().controlSize(.small).colorScheme(.dark)
            } else {
                Image(systemName: error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(error ? Color.orange : Color.sea)
                    .font(.system(size: 21))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 12)).foregroundStyle(Color.dusk)
                    .lineLimit(error ? 3 : 1).truncationMode(.middle).help(detail)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle {
                Button(actionTitle, action: action).buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.sea)
            }
            if !busy { RoundButton(name: "xmark", tip: "Закрыть", dark: true, action: dismiss) }
        }
        .padding(.horizontal, 16).frame(width: 415, height: error ? 96 : 72)
        .background(Color.deep, in: RoundedRectangle(cornerRadius: 18))
    }
}

@MainActor
final class QuickConvert {
    private var toast: FloatingPanel?
    private var expiry: Task<Void, Never>?
    private var task: Task<Void, Never>?
    private var queue: [QuickBatch] = []
    private let converter = Converter()
    var requestLicense: (() -> Void)?
    private(set) var last: [URL] = []
    var running: Bool { task != nil }

    func submit(_ selection: QuickSelection, _ format: String) {
        guard (try? License.read()) != nil else { requestLicense?(); return }
        do {
            queue.append(try selection.batch(to: format))
            next()
        } catch { failure(error.localizedDescription) }
    }

    func failure(_ text: String) {
        show("Не удалось преобразовать", text, error: true)
    }

    private func next() {
        guard !queue.isEmpty, task == nil else { return }
        let batch = queue.removeFirst()
        task = Task { [self] in
            defer { task = nil; next() }
            let report = await batch.run(started: { index, job in
                let count = batch.jobs.count
                let step = count > 1 ? " · \(index) из \(count)" : ""
                show("Конвертация в " + job.target.uppercased() + step, job.source.lastPathComponent,
                     busy: true, action: "Отмена") { [weak self] in self?.task?.cancel() }
            }, convert: { try await converter.convert($0) })
            summarize(report, batch: batch)
        }
    }

    private func summarize(_ report: QuickBatch.Report, batch: QuickBatch) {
        let files = report.outputs
        if !files.isEmpty { last = files }
        let errors = report.errors.count
        let single = batch.jobs.count + batch.unchanged == 1
        let title: String
        let detail: String
        if report.cancelled {
            title = "Остановлено"
            detail = "Сохранено файлов · \(files.count) из \(batch.jobs.count)"
        } else if errors > 0 {
            title = single ? "Не удалось преобразовать" : "Готово · \(files.count)   Ошибок · \(errors)"
            detail = report.errors[0]
        } else {
            title = single ? "Готово" : "Готово · \(files.count) из \(batch.jobs.count)"
            if batch.unchanged > 0 {
                detail = "Уже в выбранном формате · \(batch.unchanged)"
            } else {
                detail = single ? files[0].lastPathComponent : "Копии сохранены рядом с оригиналами"
            }
        }
        show(title, detail, error: errors > 0, action: files.isEmpty ? nil : "В Finder") { [weak self] in
            self?.close()
            NSWorkspace.shared.activateFileViewerSelecting(files)
        }
    }

    func cancelAll() {
        queue.removeAll()
        task?.cancel()
    }

    func close() {
        expiry?.cancel()
        toast?.orderOut(nil)
        toast = nil
    }

    func show(_ title: String, _ detail: String, busy: Bool = false, error: Bool = false,
              action: String? = nil, perform: @escaping () -> Void = {}) {
        close()
        let visible = QuickPanel.visibleFrame(at: NSEvent.mouseLocation)
        let height: CGFloat = error ? 96 : 72
        let box = CGRect(x: visible.maxX - 435, y: visible.maxY - height - 18, width: 415, height: height)
        let window = FloatingPanel(frame: box)
        let view = Notice(title: title, detail: detail, busy: busy, error: error, actionTitle: action,
                          action: perform, dismiss: { [weak self] in self?.close() })
        window.contentView = NSHostingView(rootView: view)
        window.setFrame(box, display: true)
        window.orderFrontRegardless()
        toast = window
        if !busy {
            expiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(error ? 10 : 5)) } catch { return }
                self?.close()
            }
        }
    }
}
