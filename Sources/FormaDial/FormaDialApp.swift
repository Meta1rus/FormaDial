import AppKit
import ApplicationServices
import DialKit
import ServiceManagement
import SwiftUI

@main
enum FormaDialApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = Workspace()
    private let picker = QuickPanel()
    private let quick = QuickConvert()
    private lazy var hold = FinderHold(picker)
    private var item: NSStatusItem!
    private var batch: NSWindow?
    private var setup: NSWindow?
    private var settingsWindow: NSWindow?
    private var timer: Timer?
    private var launchedWithFile = false
    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["holdEnabled": true])
        hold.enabled = defaults.bool(forKey: "holdEnabled")
        let settings = DialPreferences(defaults: defaults)
        hold.delay = settings.delay
        picker.transparency = settings.transparency
        hold.failed = { [weak self] message in self?.quick.failure(message) }
        hold.chosen = { [weak self] url, ext in self?.quick.submit(url, ext) }
        quick.requestLicense = { [weak self] in self?.showLicense() }
        NSApp.servicesProvider = self
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath.circle",
                                      accessibilityDescription: "FormaDial")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        configureCommands()
        updateAccess()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateAccess() }
        }
        if !launchedWithFile && !defaults.bool(forKey: "introSeen") && !hold.running {
            showSetup()
        }
    }

    private func updateAccess() {
        let wasRunning = hold.running
        hold.refresh()
        item.button?.toolTip = "FormaDial · " + (hold.running ? "Удерживайте файл в Finder" :
            hold.enabled ? "Настроить доступ" : "Жест выключен")
        if hold.running && !wasRunning && setup?.isVisible == true {
            hideSetup()
            quick.show("Удержание включено", "Зажмите файл в Finder и выберите формат.")
        }
    }

    private func command(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let button = NSMenuItem(title: title, action: action, keyEquivalent: key)
        button.target = self
        return button
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(command("FormaDial", nil))
        let toggle = command("Удержание в Finder", #selector(enableHold))
        toggle.state = hold.enabled ? .on : .off
        menu.addItem(toggle)
        if hold.enabled && !hold.running {
            menu.addItem(command("Настроить универсальный доступ…", #selector(showSetup)))
        }
        let settings = DialPreferences(defaults: defaults)
        menu.addItem(command("Настройки круга…  ·  \(settings.seconds) с", #selector(editSettings)))
        let login = command("Запускать при входе", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(command("Выбрать файлы для круга…", #selector(selectFile)))
        if !quick.last.isEmpty {
            let name = quick.last.count > 1 ? "Показать последние результаты" : "Показать последний результат"
            menu.addItem(command(name, #selector(reveal)))
        }
        if quick.running { menu.addItem(command("Отменить конвертацию", #selector(cancel))) }
        menu.addItem(command("Пакетная обработка…", #selector(showBatch)))
        menu.addItem(command("Поддерживаемые форматы…", #selector(showGuide)))
        menu.addItem(command("Лицензия…", #selector(showLicense)))
        menu.addItem(.separator())
        menu.addItem(command("Выйти из FormaDial", #selector(quit), key: "q"))
    }

    private func configureCommands() {
        let root = NSMenu()
        let main = NSMenu()
        main.addItem(command("Настройки круга…", #selector(editSettings), key: ","))
        main.addItem(command("Выйти из FormaDial", #selector(quit), key: "q"))
        root.addItem(withTitle: "FormaDial", action: nil, keyEquivalent: "").submenu = main
        let files = NSMenu(title: "Файл")
        files.addItem(command("Добавить файлы…", #selector(addFiles), key: "o"))
        let folder = command("Добавить папку…", #selector(addFolder), key: "O")
        folder.keyEquivalentModifierMask = [.command, .shift]
        files.addItem(folder)
        files.addItem(command("Конвертировать", #selector(convert), key: "\r"))
        files.addItem(command("Остановить", #selector(cancel), key: "."))
        files.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        root.addItem(withTitle: "Файл", action: nil, keyEquivalent: "").submenu = files
        let formats = NSMenu(title: "Формат")
        for (name, action, key) in [("Предыдущий", #selector(previous), NSLeftArrowFunctionKey),
                                    ("Следующий", #selector(next), NSRightArrowFunctionKey)] {
            let button = command(name, action, key: String(UnicodeScalar(key)!))
            button.keyEquivalentModifierMask = []
            formats.addItem(button)
        }
        root.addItem(withTitle: "Формат", action: nil, keyEquivalent: "").submenu = formats
        NSApp.mainMenu = root
    }

    @objc private func enableHold() {
        hold.enabled.toggle()
        defaults.set(hold.enabled, forKey: "holdEnabled")
        updateAccess()
        if hold.enabled && !hold.running { showSetup() }
    }

    @objc private func editSettings() {
        if let window = settingsWindow, window.isVisible { present(window); return }
        let view = SettingsView(settings: DialPreferences(defaults: defaults)) { [weak self] value in
            guard let self else { return }
            if let value {
                value.save(in: self.defaults)
                self.hold.delay = value.delay
                self.picker.transparency = value.transparency
            }
            self.settingsWindow?.close()
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable]
        window.title = "Настройки круга"
        window.isReleasedWhenClosed = false
        window.center()
        settingsWindow = window
        present(window)
    }

    @objc private func toggleLogin() {
        do {
            switch SMAppService.mainApp.status {
            case .enabled: try SMAppService.mainApp.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch { quick.show("Не удалось изменить автозапуск", error.localizedDescription, error: true) }
    }

    @objc private func showSetup() {
        if setup == nil {
            let view = SetupView(grant: { [weak self] in self?.grant() },
                                 finish: { [weak self] in self?.hideSetup() },
                                 tryFile: { [weak self] in self?.hideSetup(); self?.selectFile() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "FormaDial"
            window.isReleasedWhenClosed = false
            window.center()
            setup = window
        }
        defaults.set(true, forKey: "introSeen")
        present(setup)
    }

    private func grant() {
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func hideSetup() { setup?.orderOut(nil) }

    @objc private func showBatch() {
        if batch == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 700),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "FormaDial"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.backgroundColor = NSColor(Color.paper)
            window.contentView = NSHostingView(rootView: MainView(model: model))
            window.contentMinSize = NSSize(width: 920, height: 640)
            window.setFrameAutosaveName("FormaDialBatch")
            window.center()
            batch = window
        }
        present(batch)
    }

    private func present(_ window: NSWindow?) {
        picker.dismiss()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func addFiles() { showBatch(); model.openFiles() }
    @objc private func addFolder() { showBatch(); model.openFiles(folders: true) }
    @objc private func convert() { model.start() }
    @objc private func cancel() { if quick.running { quick.cancelAll() } else { model.cancel() } }
    @objc private func previous() { model.step(-1) }
    @objc private func next() { model.step(1) }
    @objc private func showLicense() { showBatch(); model.panel = .license }
    @objc private func showGuide() { showBatch(); model.panel = .guide }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func reveal() {
        if !quick.last.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(quick.last) }
    }

    @objc private func selectFile() {
        NSApp.activate(ignoringOtherApps: true)
        let open = NSOpenPanel()
        open.allowsMultipleSelection = true
        open.prompt = "Показать круг"
        if open.runModal() == .OK { receive(open.urls) }
    }

    private func receive(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        launchedWithFile = true
        hideSetup()
        if urls.contains(where: { $0.hasDirectoryPath || $0.pathExtension.lowercased() == "fdlicense" }) {
            showBatch()
            model.add(urls)
            return
        }
        do {
            let selection = try QuickSelection(urls, formats: model.formats)
            picker.show(selection, at: NSEvent.mouseLocation, held: false) { [weak self] items, target in
                self?.quick.submit(items, target)
            }
        } catch {
            if urls.count > 1 {
                quick.show("Нет общего формата", error.localizedDescription, error: true, action: "Пакетно") { [weak self] in
                    self?.quick.close()
                    self?.showBatch()
                    self?.model.add(urls)
                }
            } else { quick.failure(error.localizedDescription) }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) { receive(urls) }

    @objc func convertFiles(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            receive(urls)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { hold.running ? showBatch() : showSetup() }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        timer?.invalidate()
        hold.stop()
        picker.dismiss()
        guard model.busy || quick.running else { return .terminateNow }
        model.cancel()
        quick.cancelAll()
        Task {
            while model.busy || quick.running { try? await Task.sleep(for: .milliseconds(100)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
