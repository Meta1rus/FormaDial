import ApplicationServices
import AppKit
import DialKit

/// Only Finder receives this process-specific filter. No keyboard events are requested.
private let mouseCallback: CGEventTapCallBack = { proxy, type, event, context in
    guard let context else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<FinderHold>.fromOpaque(context).takeUnretainedValue()
    let consume = MainActor.assumeIsolated { controller.receive(type, event: event, proxy: proxy) }
    return consume ? nil : Unmanaged.passUnretained(event)
}

@MainActor
final class FinderHold {
    private let picker: QuickPanel
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var finderPID: pid_t = -1
    private var needsPIDCheck = false
    private var hold = Hold()
    private var press = DeferredPress<CGEvent>()
    private var timeout: Task<Void, Never>?
    private let formats = Formats()
    var enabled = true
    var delay = DialPreferences.defaultDelay
    var chosen: ((QuickSelection, String) -> Void)?
    var failed: ((String) -> Void)?
    var running: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    init(_ picker: QuickPanel) { self.picker = picker }

    func refresh() {
        guard enabled, AXIsProcessTrusted(),
              let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            if tap != nil { stop() }
            return
        }
        let pid = finder.processIdentifier
        if running && pid == finderPID { return }
        stop()
        let mouse: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        let mask = mouse.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let targeted = CGEvent.tapCreateForPid(pid: pid, place: .headInsertEventTap, options: .defaultTap,
                                               eventsOfInterest: mask, callback: mouseCallback, userInfo: context)
        needsPIDCheck = targeted == nil
        guard let tap = targeted ?? CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .headInsertEventTap,
                                                       options: .defaultTap, eventsOfInterest: mask,
                                                       callback: mouseCallback, userInfo: context) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        finderPID = pid
        self.tap = tap
        self.source = source
    }

    func stop() {
        abort()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        finderPID = -1
    }

    private func abort() {
        if hold.active { picker.dismiss() }
        hold.reset()
        press.begin(nil)
        timeout?.cancel()
        timeout = nil
    }

    private func cocoa(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
    }

    fileprivate func receive(_ type: CGEventType, event: CGEvent, proxy: CGEventTapProxy) -> Bool {
        if needsPIDCheck, type != .tapDisabledByTimeout, type != .tapDisabledByUserInput,
           event.getIntegerValueField(.eventTargetUnixProcessID) != Int64(finderPID) {
            if type == .leftMouseDown || type == .leftMouseUp { abort() }
            return false
        }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            abort()
            if let tap, enabled { CGEvent.tapEnable(tap: tap, enable: true) }
        case .leftMouseDown:
            abort()
            let flags: CGEventFlags = [.maskCommand, .maskControl, .maskShift, .maskAlternate]
            guard event.flags.intersection(flags).isEmpty else { return false }
            let point = event.location
            let deadline = ContinuousClock.now.advanced(by: .seconds(delay))
            let deferDown = FinderItem.deferPress(at: point, finderPID: finderPID)
            guard deferDown || event.getIntegerValueField(.mouseEventClickState) <= 1 else { return false }
            press.begin(deferDown ? event.copy() : nil)
            let ticket = hold.begin(at: point)
            timeout = Task { [weak self] in
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                await self?.resolve(at: point, ticket: ticket)
            }
            return press.pending
        case .leftMouseDragged:
            if hold.drag(to: event.location) {
                picker.track(at: cocoa(event.location))
                return true
            }
            if hold.origin == nil {
                timeout?.cancel()
                press.take()?.tapPostEvent(proxy)
            }
            return press.pending || press.claimed
        case .leftMouseUp:
            let consume = press.claimed
            // Send a deferred plain press before its release, never after a picker gesture.
            press.take()?.tapPostEvent(proxy)
            if hold.active {
                let point = cocoa(event.location)
                let moved = hold.travelled
                hold.reset()
                press.begin(nil)
                DispatchQueue.main.async { [weak self] in self?.picker.release(at: point, moved: moved) }
            } else { abort() }
            return consume
        case .rightMouseDown, .otherMouseDown: abort()
        default: break
        }
        return false
    }

    private func resolve(at point: CGPoint, ticket: Int) async {
        guard hold.waiting(for: ticket) else { return }
        let pid = finderPID, formats = formats
        let lookup = Task.detached(priority: .userInitiated) { () throws -> QuickSelection? in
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
        }
        let result = await withTaskCancellationHandler(operation: { await lookup.result }, onCancel: { lookup.cancel() })
        guard !Task.isCancelled, hold.waiting(for: ticket), finderPID == pid else { return }
        do {
            guard let selection = try result.get(), hold.activate(ticket) else { return }
            press.claim()
            picker.show(selection, at: cocoa(point), held: true) { [weak self] items, format in
                self?.chosen?(items, format)
            }
        } catch {
            press.claim()
            failed?(error.localizedDescription)
        }
    }
}
