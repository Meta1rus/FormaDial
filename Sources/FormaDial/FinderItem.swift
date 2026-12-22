import AppKit
import ApplicationServices
import DialKit

enum FinderItem {
    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func link(_ element: AXUIElement) -> URL? {
        guard let raw = attribute(element, kAXURLAttribute) else { return nil }
        let url = (raw as? URL) ?? (raw as? String).flatMap { URL(string: $0) }
        guard let url, url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else { return nil }
        return url.standardizedFileURL
    }

    /// Never pick the previous Finder selection when the user holds empty space.
    static func at(_ point: CGPoint, finderPID: pid_t) -> URL? {
        let finder = AXUIElementCreateApplication(finderPID)
        AXUIElementSetMessagingTimeout(finder, 0.15)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(finder, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return nil }
        var pid: pid_t = -1
        guard AXUIElementGetPid(element, &pid) == .success, pid == finderPID else { return nil }
        let boundaries: Set<String> = [kAXWindowRole, kAXApplicationRole, kAXTableRole, kAXOutlineRole, kAXBrowserRole,
                                       kAXScrollAreaRole, kAXListRole, kAXToolbarRole, "AXLayoutArea", "AXSplitGroup"]
        var filename: String?
        for _ in 0..<7 {
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            if boundaries.contains(role) { break }
            if let url = link(element) { return url }
            if filename == nil { filename = attribute(element, kAXFilenameAttribute) as? String }
            if role == kAXRowRole || role == kAXCellRole {
                // In list view the URL can belong to the icon in the name column.
                let cells = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
                for cell in cells.prefix(4) {
                    if let url = link(cell) { return url }
                    let parts = attribute(cell, kAXChildrenAttribute) as? [AXUIElement] ?? []
                    for part in parts.prefix(5) {
                        if let url = link(part) { return url }
                    }
                }
            }
            guard let parent = attribute(element, kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = parent as! AXUIElement
        }
        if let filename, filename.hasPrefix("/") { return URL(fileURLWithPath: filename) }
        return nil
    }
}
