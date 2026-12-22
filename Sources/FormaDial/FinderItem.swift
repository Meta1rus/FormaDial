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

    /// The hit item must belong to this selection, in this window or on this desktop.
    /// No clipboard, global Finder selection or file-name guessing is involved.
    static func at(_ point: CGPoint, finderPID: pid_t) throws -> [URL]? {
        let finder = AXUIElementCreateApplication(finderPID)
        AXUIElementSetMessagingTimeout(finder, 0.15)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(finder, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return nil }
        var pid: pid_t = -1
        guard AXUIElementGetPid(element, &pid) == .success, pid == finderPID else { return nil }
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
