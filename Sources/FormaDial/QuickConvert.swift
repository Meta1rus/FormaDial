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
    private var queue: [Job] = []
    private let converter = Converter()
    var requestLicense: (() -> Void)?
    var last: URL?
    var running: Bool { task != nil }

    func submit(_ source: URL, _ format: String) {
        guard (try? License.read()) != nil else { requestLicense?(); return }
        let job = Job(source, to: format)
        queue.append(job)
        next()
    }

    private func next() {
        guard !queue.isEmpty, task == nil else { return }
        let job = queue.removeFirst()
        show("Конвертация в " + job.target.uppercased(), job.source.lastPathComponent, busy: true,
             action: "Отмена") { [weak self] in self?.task?.cancel() }
        task = Task { [self] in
            defer { task = nil; next() }
            do {
                let output = try await converter.convert(job)
                last = output
                show("Готово", output.lastPathComponent, action: "В Finder") { [weak self] in
                    self?.close()
                    NSWorkspace.shared.activateFileViewerSelecting([output])
                }
            } catch is CancellationError {
                close()
            } catch {
                show("Не удалось преобразовать", error.localizedDescription, error: true)
            }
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
