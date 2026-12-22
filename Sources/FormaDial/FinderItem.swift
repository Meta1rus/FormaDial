import AppKit
import ApplicationServices
import DialKit

enum FinderItem {
    private static let containers: Set<String> = [
        kAXTableRole, kAXOutlineRole, kAXBrowserRole, kAXScrollAreaRole,
        kAXListRole, "AXLayoutArea", "AXSplitGroup", "AXGrid", "AXColumn"
    ]

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func parent(_ element: AXUIElement) -> AXUIElement? {
        guard let raw = attribute(element, kAXParentAttribute),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private static func link(_ element: AXUIElement) -> URL? {
        if let raw = attribute(element, kAXURLAttribute) {
            let url = (raw as? URL) ?? (raw as? String).flatMap { URL(string: $0) }
            if let url, url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" {
                return url.standardizedFileURL
            }
        }
        if let filename = attribute(element, kAXFilenameAttribute) as? String, filename.hasPrefix("/") {
            return URL(fileURLWithPath: filename).standardizedFileURL
        }
        return nil
    }

    // List view puts AXURL on the text field in a cell, not necessarily on AXRow.
    private static func itemURL(_ element: AXUIElement, depth: Int) -> URL? {
        if let url = link(element) { return url }
        guard depth > 0 else { return nil }
        let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        for child in children {
            if let url = itemURL(child, depth: depth - 1) { return url }
        }
        return nil
    }

    private static func selectedItems(_ container: AXUIElement, role: String) -> [AXUIElement]? {
        for name in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute] {
            if let selection = attribute(container, name) as? [AXUIElement], !selection.isEmpty {
                return selection
            }
        }
        // Some desktop and icon views only mark individual children as selected.
        guard ["AXLayoutArea", "AXGrid", kAXListRole, kAXGroupRole].contains(role),
              let items = attribute(container, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        let selected = items.filter { attribute($0, kAXSelectedAttribute) as? Bool == true }
        return selected.isEmpty ? nil : selected
    }

    private static func hit(at point: CGPoint, pid: pid_t, timeout: Float) -> AXUIElement? {
        let finder = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(finder, timeout)
        var object: AXUIElement?
        guard AXUIElementCopyElementAtPosition(finder, Float(point.x), Float(point.y), &object) == .success,
              let object else { return nil }
        var actual: pid_t = -1
        guard AXUIElementGetPid(object, &actual) == .success, actual == pid else { return nil }
        return object
    }

    /// Keep thumbnail presses away from Finder's inline player until a click is
    /// confirmed. Also preserve existing selections that Finder may collapse.
    /// No directory enumeration or file I/O runs in the mouse callback.
    static func deferPress(at point: CGPoint, finderPID: pid_t) -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(38))
        guard var element = hit(at: point, pid: finderPID, timeout: 0.02) else { return false }
        for _ in 0..<4 {
            guard ContinuousClock.now < deadline else { break }
            AXUIElementSetMessagingTimeout(element, 0.012)
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            if containers.contains(role) || role == kAXWindowRole || role == kAXToolbarRole { break }
            // The thumbnail can expose only an image, with the file URL on its sibling.
            if role == kAXImageRole || role == kAXCellRole { return true }
            if role == kAXButtonRole {
                let name = (attribute(element, kAXDescriptionAttribute) as? String ?? "").lowercased()
                if name.contains("воспроиз") || name.contains("play") { return true }
            }
            if let file = link(element), let family = Formats.family(file.pathExtension) {
                if family == .video || family == .audio { return true }
                if attribute(element, kAXSelectedAttribute) as? Bool == true { return true }
            }
            if role == kAXRowRole {
                return attribute(element, kAXSelectedAttribute) as? Bool == true
            }
            guard let next = parent(element) else { break }
            element = next
        }
        return false
    }

    /// The hit item must belong to this selection, in this window or on this desktop.
    /// No clipboard, global Finder selection or file-name guessing is involved.
    static func at(_ point: CGPoint, finderPID: pid_t) throws -> [URL]? {
        guard var element = hit(at: point, pid: finderPID, timeout: 0.15) else { return nil }
        var anchor: URL?
        var host: AXUIElement?
        for _ in 0..<14 {
            try Task.checkCancellation()
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            if [kAXWindowRole, kAXApplicationRole, kAXToolbarRole].contains(role) { break }
            let container = containers.contains(role)
            if anchor == nil {
                if container { return nil }
                let row = role == kAXRowRole || role == kAXCellRole
                anchor = itemURL(element, depth: row ? 3 : 0)
                if anchor != nil { host = element }
            } else if let file = anchor, container || role == kAXGroupRole {
                if let selection = selectedItems(element, role: role), selection.count > 1 {
                    var urls: [URL] = []
                    for item in selection {
                        try Task.checkCancellation()
                        if let url = itemURL(item, depth: 3) { urls.append(url) }
                    }
                    if urls.contains(file) || (host.map { current in selection.contains { CFEqual($0, current) } } ?? false) {
                        guard urls.count == selection.count, urls.contains(file) else {
                            throw ConversionError("Finder передал не все пути. Выделите только файлы или используйте «Службы» в Finder.")
                        }
                        return QuickSelection.anchored(at: file, selected: urls)
                    }
                }
            }
            guard let next = parent(element) else { break }
            element = next
        }
        return anchor.map { [$0] }
    }
}
