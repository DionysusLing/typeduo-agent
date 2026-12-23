import Cocoa
import ScreenCaptureKit
import Security

enum Stop: String, Error {
    case documentTitle, documentButtons, panelTitle, closed, defaultMode, interrupted, dock, panel, field, page, front
    case permission, target, control, hidden, changed, covered, transport, agent, challenge, timeout, rejected, unexpected
}

struct Sharing {
    // One immutable target per Controller invocation. Never infer it from focus.
    // Only the dedicated, explicitly selected parallel command permits a
    // non-main window and ordinary overlap. Still require a fresh visual challenge.
    static var parallel:Bool { CommandLine.arguments.contains("--background") }
    static var title:String { (try? AgentLink.peer()["title"]) ?? "" }
    static func matchesAX(_ value:String?) -> Bool { !title.isEmpty && value==title }
    let window: SCWindow
    let pid: pid_t
    let sharedID: String

    static func attr(_ e: AXUIElement, _ name: String) -> Any? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e,name as CFString,&value) == .success else { return nil }
        return value
    }
    static func children(_ e: AXUIElement) -> [AXUIElement] {
        attr(e,"AXChildren") as? [AXUIElement] ?? []
    }
    static func identify(_ pid: pid_t, diagnostics: Bool) throws -> String {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.3)
        let matches = (attr(app,"AXWindows") as? [AXUIElement] ?? []).filter { matchesAX(attr($0,"AXTitle") as? String) }
        guard matches.count == 1, let win = matches.first else { throw Stop.target }
        guard attr(win,"AXMinimized") as? Bool == false, (parallel || attr(win,"AXMain") as? Bool == true) else { throw Stop.hidden }
        let top = children(win)
        guard !top.contains(where:{attr($0,"AXRole") as? String=="AXSheet"}) else {throw Stop.control}
        let screens = top.filter { attr($0,"AXRole") as? String == "AXSharedScreen" }
        let bars = top + top.filter { attr($0,"AXRole") as? String == "AXGroup" }.flatMap(children)
        let controls = bars.filter { attr($0,"AXRole") as? String == "AXToolbar" }.flatMap(children)
            .filter { attr($0,"AXHelp") as? String == "Control Screen" }
        if diagnostics {
            print("screens=\(screens.count) controls=\(controls.count) roles=\(top.compactMap { attr($0,"AXRole") as? String })")
            for e in screens + controls {
                print("selected=\(String(describing:attr(e,"AXSelected"))) enabled=\(String(describing:attr(e,"AXEnabled"))) value=\(String(describing:attr(e,"AXValue") as? NSNumber)) title=\(attr(e,"AXTitle") as? String == title) id=\(attr(e,"AXIdentifier") != nil)")
            }
        }
        guard controls.count == 1, let control = controls.first,
              attr(control,"AXEnabled") as? Bool == true, attr(control,"AXValue") as? Int == 1 else { throw Stop.control }
        guard screens.count == 1, let screen = screens.first, attr(screen,"AXTitle") as? String == title,
              attr(screen,"AXSelected") as? Bool == true, attr(screen,"AXValue") as? Int == 1,
              let id = attr(screen,"AXIdentifier") as? String, !id.isEmpty else { throw Stop.target }
        return id
    }

    static func isCursor(layer:Int, system:Bool, box:CGRect, pointer:CGPoint?) -> Bool {
        guard layer==Int(CGWindowLevelForKey(.cursorWindow)), system,
              box.width<=64,box.height<=64,let pointer else {return false}
        return box.contains(pointer)
    }

    // A local click marker is not part of the captured Screen Sharing window.
    // Match the live signed process as well as the marker, never just its name.
    static func isClickMarker(layer:Int,box:CGRect,frame:CGRect,owner:pid_t) -> Bool {
        guard (layer==102 && frame.insetBy(dx:0,dy:58).contains(box)) || (parallel && layer==0),
              box.size==CGSize(width:126,height:126),
              NSRunningApplication(processIdentifier:owner)?.bundleIdentifier=="com.openai.sky.CUAService" else {return false}
        let spec = #"anchor apple generic and identifier "com.openai.sky.CUAService" and certificate leaf[subject.OU] = "2DC432GLL2""#
        var code:SecCode?,rule:SecRequirement?
        let attributes=[kSecGuestAttributePid as String:owner] as CFDictionary
        return SecCodeCopyGuestWithAttributes(nil,attributes,[],&code) == errSecSuccess &&
            SecRequirementCreateWithString(spec as CFString,[],&rule) == errSecSuccess &&
            code != nil && rule != nil && SecCodeCheckValidity(code!,[],rule) == errSecSuccess
    }

    static func current(_ diagnostics: Bool = false) async throws -> Sharing {
        guard CGPreflightScreenCaptureAccess(), AXIsProcessTrusted() else { throw Stop.permission }
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        let matches = content.windows.filter {
            $0.owningApplication?.bundleIdentifier == "com.apple.ScreenSharing" && $0.title == title && $0.isOnScreen
        }
        if diagnostics { print("visible=\(matches.count)") }
        guard matches.count == 1, let w = matches.first, let owner = w.owningApplication,
              w.windowLayer == 0, w.frame.width >= 520, w.frame.height >= 340,
              let app = NSRunningApplication(processIdentifier:owner.processID),
              app.bundleURL?.path == "/System/Applications/Utilities/Screen Sharing.app" else { throw Stop.target }
        let pid = owner.processID
        guard content.displays.contains(where: { $0.frame.contains(w.frame) }) else { throw Stop.hidden }
        let id = try identify(pid, diagnostics:diagnostics)
        try visible(w,pid,app,diagnostics)
        return Sharing(window:w,pid:pid,sharedID:id)
    }

    private static func visible(_ w:SCWindow,_ pid:pid_t,_ app:NSRunningApplication,_ diagnostics:Bool) throws {
        guard let above = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow,.excludeDesktopElements],w.windowID) as? [[String:Any]] else { throw Stop.hidden }
        let blockers = above.filter { info in
            guard let bounds = info[kCGWindowBounds as String] as? [String:Any],
                  let box = CGRect(dictionaryRepresentation:bounds as CFDictionary),
                  let owner = info[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = info[kCGWindowLayer as String] as? Int else { return true }
            // Screen Sharing's own titlebar indicator and Dock's desktop-sized
            // hit surface are present even on a clear foreground window.
            if owner == pid && layer == 0 && box.width <= 80 && box.height <= 24 &&
                w.frame.divided(atDistance:52,from:.minYEdge).slice.contains(box) { return false }
            if layer == 20 && box.contains(w.frame) &&
                NSRunningApplication(processIdentifier:owner)?.bundleURL?.path == "/System/Library/CoreServices/Dock.app" { return false }
            if info[kCGWindowAlpha as String] as? CGFloat == 0 { return false }
            // ScreenCaptureKit excludes the actual system cursor (showsCursor=false).
            if isCursor(layer:layer,system:info[kCGWindowOwnerName as String] as? String=="Window Server"
                        && NSRunningApplication(processIdentifier:owner)==nil,box:box,
                        pointer:CGEvent(source:nil)?.location) {return false}
            // The per-window capture excludes other applications. Preserve refusal for
            // system overlays and sharing dialogs, even in explicit parallel mode.
            if parallel && layer==0 {
                if owner != pid && NSRunningApplication(processIdentifier:owner)?.activationPolicy == .regular {return false}
            }
            // Quarantine all remaining overlap except tiny floating badges below the
            // recognition region, well clear of both the mark and the toolbar.
            let overlap = box.intersection(w.frame)
            // System status dots in the far corner, outside the control and code regions.
            if layer >= 2147483630 && overlap.width <= 24 && overlap.height <= 24 &&
               overlap.minX >= w.frame.maxX-24 && overlap.maxY <= w.frame.minY+24 { return false }
            if isClickMarker(layer:layer,box:box,frame:w.frame,owner:owner) {
                if diagnostics {print("signed click marker")}
                return false
            }
            if diagnostics && !overlap.isNull {print("intersection",overlap.offsetBy(dx:-w.frame.minX,dy:-w.frame.minY),layer)}
            if layer == 3 && overlap.width <= 96 && overlap.height <= 90 &&
               overlap.minY >= w.frame.maxY - w.frame.height*0.12 { return false }
            return box.intersects(w.frame.insetBy(dx:2,dy:2))
        }
        if diagnostics {
            print("size=\(w.frame.size) blockers=\(blockers.count) layers=\(blockers.compactMap{$0[kCGWindowLayer as String] as? Int})")
        }
        guard blockers.isEmpty else { throw Stop.covered }
        guard !app.isHidden, let login = CGSessionCopyCurrentDictionary() as? [String:Any],
              login["kCGSSessionOnConsoleKey"] as? Bool == true,
              login["CGSSessionScreenIsLocked"] as? Bool != true else { throw Stop.hidden }
    }

    // Between full ScreenCaptureKit checks, query this exact window and
    // its actual occluders, rather than enumerating every shareable app.
    func validateFrame() throws {
        guard CGPreflightScreenCaptureAccess(),AXIsProcessTrusted(),
              let app=NSRunningApplication(processIdentifier:pid), (Self.parallel || app.isActive),
              app.bundleURL?.path=="/System/Applications/Utilities/Screen Sharing.app",
              let list=CGWindowListCopyWindowInfo([.optionIncludingWindow],window.windowID) as? [[String:Any]],
              list.count==1,let entry=list.first,
              entry[kCGWindowNumber as String] as? CGWindowID==window.windowID,
              entry[kCGWindowOwnerPID as String] as? pid_t==pid,
              entry[kCGWindowIsOnscreen as String] as? Bool==true,
              entry[kCGWindowLayer as String] as? Int==0,
              entry[kCGWindowName as String] as? String==Self.title,
              let rect=entry[kCGWindowBounds as String] as? [String:Any],
              CGRect(dictionaryRepresentation:rect as CFDictionary)==window.frame,
              try Self.identify(pid,diagnostics:false)==sharedID else {throw Stop.changed}
        try Self.visible(window,pid,app,false)
    }

    func validate() async throws {
        let updated = try await Self.current()
        guard updated.window.windowID == window.windowID, updated.pid == pid,
              updated.sharedID == sharedID, updated.window.frame == window.frame else { throw Stop.changed }
    }
}
