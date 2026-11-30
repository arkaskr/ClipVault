import AppKit
import ApplicationServices

/// Resolves the best screen origin for the floating popup near the active typing caret,
/// focused input field, or mouse pointer, clamped within the active screen's visible frame.
enum CursorPositionService {
    static func popupOrigin(
        forPanelSize panelSize: NSSize,
        targetApplication: NSRunningApplication?
    ) -> NSPoint {
        if let anchorRect = focusedInputRect(for: targetApplication) {
            return originAnchored(to: anchorRect, panelSize: panelSize)
        }

        let mouseLocation = NSEvent.mouseLocation
        let screen = screenContaining(point: mouseLocation) ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let rawOrigin = NSPoint(
            x: mouseLocation.x,
            y: mouseLocation.y - panelSize.height - 8
        )
        return clamp(origin: rawOrigin, panelSize: panelSize, inside: visibleFrame)
    }

    private static func focusedInputRect(for targetApplication: NSRunningApplication?) -> NSRect? {
        guard AXIsProcessTrusted(),
              let pid = targetApplication?.processIdentifier ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(pid)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success, let focusedElement = focusedRef else {
            return nil
        }

        let axElement = focusedElement as! AXUIElement

        // 1. Try exact text caret bounds (`kAXBoundsForRangeParameterizedAttribute`).
        var selectedRangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            axElement,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeRef
        ) == .success, let selectedRangeRef {
            var boundsRef: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                axElement,
                kAXBoundsForRangeParameterizedAttribute as CFString,
                selectedRangeRef,
                &boundsRef
            ) == .success,
               let boundsRef,
               CFGetTypeID(boundsRef) == AXValueGetTypeID() {
                var cgRect = CGRect.zero
                let axValue = boundsRef as! AXValue
                if AXValueGetValue(axValue, .cgRect, &cgRect),
                   cgRect.height > 0,
                   let converted = convertAXRectToAppKit(cgRect) {
                    return converted
                }
            }
        }

        // 2. Fallback to the focused input control's frame (common for browser/Electron text fields).
        if let elementRect = elementFrame(of: axElement),
           elementRect.width > 10,
           elementRect.height > 10,
           elementRect.height <= 180 {
            return elementRect
        }

        return nil
    }

    private static func elementFrame(of element: AXUIElement) -> NSRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        let posValue = posRef as! AXValue
        let sizeValue = sizeRef as! AXValue
        guard AXValueGetValue(posValue, .cgPoint, &point),
              AXValueGetValue(sizeValue, .cgSize, &size) else {
            return nil
        }

        return convertAXRectToAppKit(CGRect(origin: point, size: size))
    }

    private static func convertAXRectToAppKit(_ axRect: CGRect) -> NSRect? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else {
            return nil
        }

        let converted = NSRect(
            x: axRect.origin.x,
            y: primaryHeight - axRect.origin.y - axRect.height,
            width: axRect.width,
            height: axRect.height
        )

        let center = NSPoint(x: converted.midX, y: converted.midY)
        guard screenContaining(point: center) != nil else {
            return nil
        }
        return converted
    }

    private static func originAnchored(to anchorRect: NSRect, panelSize: NSSize) -> NSPoint {
        let center = NSPoint(x: anchorRect.midX, y: anchorRect.midY)
        let screen = screenContaining(point: center) ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let gap: CGFloat = 6
        let belowY = anchorRect.minY - panelSize.height - gap
        let aboveY = anchorRect.maxY + gap

        let chosenY: CGFloat
        if belowY >= visibleFrame.minY + 8 {
            chosenY = belowY
        } else if aboveY + panelSize.height <= visibleFrame.maxY - 8 {
            chosenY = aboveY
        } else {
            chosenY = belowY
        }

        return clamp(
            origin: NSPoint(x: anchorRect.minX, y: chosenY),
            panelSize: panelSize,
            inside: visibleFrame
        )
    }

    private static func screenContaining(point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    private static func clamp(origin: NSPoint, panelSize: NSSize, inside bounds: NSRect) -> NSPoint {
        let margin: CGFloat = 8
        let minX = bounds.minX + margin
        let maxX = max(minX, bounds.maxX - panelSize.width - margin)
        let minY = bounds.minY + margin
        let maxY = max(minY, bounds.maxY - panelSize.height - margin)

        return NSPoint(
            x: min(max(origin.x, minX), maxX),
            y: min(max(origin.y, minY), maxY)
        )
    }
}
