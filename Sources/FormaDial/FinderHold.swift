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
    var delay = 0.6
    var chosen: ((URL, String) -> Void)?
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
        let file = await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let url = FinderItem.at(point, finderPID: pid),
                  Formats.family(url.pathExtension) != nil,
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true else { return nil }
            return url
        }.value
        guard let file, !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              CGEventSource.buttonState(.combinedSessionState, button: .left) else { return }
        let options = formats.targets(for: file.pathExtension)
        guard !options.isEmpty, hold.activate(ticket) else { return }
        picker.show(file, choices: options, at: cocoa(point), held: true) { [weak self] url, format in
            self?.chosen?(url, format)
        }
    }
}
