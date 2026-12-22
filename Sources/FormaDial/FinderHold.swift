import ApplicationServices
import AppKit
import DialKit

/// The tap is attached only to the main run loop. It never requests keyboard events.
private let mouseCallback: CGEventTapCallBack = { _, type, event, context in
    guard let context else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<FinderHold>.fromOpaque(context).takeUnretainedValue()
    let consume = MainActor.assumeIsolated { controller.receive(type, event: event) }
    return consume ? nil : Unmanaged.passUnretained(event)
}

@MainActor
final class FinderHold {
    private let picker: QuickPanel
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var hold = Hold()
    private var timeout: Task<Void, Never>?
    private let formats = Formats()
    var enabled = true
    var delay = DialPreferences.defaultDelay
    var chosen: ((QuickSelection, String) -> Void)?
    var failed: ((String) -> Void)?
    var running: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    init(_ picker: QuickPanel) { self.picker = picker }

    func refresh() {
        guard enabled, AXIsProcessTrusted() else {
            if tap != nil { stop() }
            return
        }
        if running { return }
        stop()
        let mouse: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        let mask = mouse.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: mouseCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
    }

    func stop() {
        abort()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    private func abort() {
        if hold.active { picker.dismiss() }
        hold.reset()
        timeout?.cancel()
        timeout = nil
    }

    private func cocoa(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
    }

    fileprivate func receive(_ type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            abort()
            if let tap, enabled { CGEvent.tapEnable(tap: tap, enable: true) }
        case .leftMouseDown:
            abort()
            let flags: CGEventFlags = [.maskCommand, .maskControl, .maskShift, .maskAlternate]
            guard event.flags.intersection(flags).isEmpty,
                  event.getIntegerValueField(.mouseEventClickState) <= 1 else { return false }
            let location = event.location
            let ticket = hold.begin(at: location)
            timeout = Task { [weak self, delay] in
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                await self?.resolve(at: location, ticket: ticket)
            }
        case .leftMouseDragged:
            if hold.drag(to: event.location) {
                picker.track(at: cocoa(event.location))
                return true
            }
            if hold.origin == nil { timeout?.cancel() }
        case .leftMouseUp:
            if hold.active {
                let point = cocoa(event.location)
                let moved = hold.travelled
                hold.reset()
                // Deliver the matching mouse-up to Finder before enabling click mode.
                DispatchQueue.main.async { [weak self] in self?.picker.release(at: point, moved: moved) }
            } else { abort() }
        case .rightMouseDown, .otherMouseDown: abort()
        default: break
        }
        return false
    }

    private func resolve(at point: CGPoint, ticket: Int) async {
        guard hold.waiting(for: ticket), CGEventSource.buttonState(.combinedSessionState, button: .left),
              let finder = NSWorkspace.shared.frontmostApplication, finder.bundleIdentifier == "com.apple.finder"
        else { return }
        let pid = finder.processIdentifier
        let formats = formats
        let result = await Task.detached(priority: .userInitiated) { () throws -> QuickSelection? in
            guard let files = try FinderItem.at(point, finderPID: pid), let first = files.first else { return nil }
            if files.count == 1 && Formats.family(first.pathExtension) == nil { return nil }
            for file in files {
                try Task.checkCancellation()
                let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true else {
                    if files.count == 1 { return nil }
                    throw ConversionError("Уберите папки и ссылки из выделения и повторите удержание.")
                }
            }
            return try QuickSelection(files, formats: formats)
        }.result
        guard !Task.isCancelled, hold.waiting(for: ticket),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              CGEventSource.buttonState(.combinedSessionState, button: .left) else { return }
        do {
            guard let selection = try result.get(), hold.activate(ticket) else { return }
            picker.show(selection, at: cocoa(point), held: true) { [weak self] items, format in
                self?.chosen?(items, format)
            }
        } catch { failed?(error.localizedDescription) }
    }
}
