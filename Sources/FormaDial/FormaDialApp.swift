import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Workspace()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        model.add(urls)
        show()
    }

    @objc func convertFiles(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = board.readObjects(forClasses: [NSURL.self],
                                           options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return }
        model.add(urls)
        show()
    }

    private func show() {
        NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.busy else { return .terminateNow }
        model.cancel()
        Task {
            while model.busy { try? await Task.sleep(for: .milliseconds(100)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct FormaDialApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("FormaDial", id: "converter") {
            MainView(model: delegate.model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1020, height: 700)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Добавить файлы…") { delegate.model.openFiles() }.keyboardShortcut("o")
                Button("Добавить папку…") { delegate.model.openFiles(folders: true) }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Конвертировать") { delegate.model.start() }.keyboardShortcut(.return)
                Button("Остановить") { delegate.model.cancel() }.keyboardShortcut(".")
            }
            CommandMenu("Формат") {
                Button("Предыдущий") { delegate.model.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Следующий") { delegate.model.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("Применить к совместимым") { delegate.model.applyToOthers() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .help) {
                Button("Поддерживаемые форматы") { delegate.model.panel = .guide }.keyboardShortcut("?")
                Button("Лицензия") { delegate.model.panel = .license }
            }
        }
    }
}
