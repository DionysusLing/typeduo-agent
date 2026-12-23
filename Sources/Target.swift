import Cocoa
import Carbon

func mainSync<T>(_ task: () -> T) -> T {
    if Thread.isMainThread { return task() }
    return DispatchQueue.main.sync(execute:task)
}
// Counts only. An intervening key or a left Shift mode toggle invalidates the binding.
func inputRevision() -> [UInt32] {
    [CGEventType.keyDown,.flagsChanged,.leftMouseDown].map {
        CGEventSource.counterForEventType(.combinedSessionState,eventType:$0)
    }
}
func waitFor(_ error: Failure, seconds: Double = 5, _ ready: () -> Bool) throws {
    let end = ProcessInfo.processInfo.systemUptime + seconds
    while !ready() {
        if ProcessInfo.processInfo.systemUptime >= end { throw error }
        usleep(35000)
    }
}
typealias Element = AXUIElement
func attr(_ e: Element,_ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e,key as CFString,&v) == .success ? v : nil
}
func child(_ e: Element, _ key:String) throws -> Element {
    guard let v = attr(e,key), CFGetTypeID(v) == AXUIElementGetTypeID() else { throw Failure.target }
    return v as! Element
}
func document(_ e: Element) -> URL? {
    guard let s = attr(e,"AXDocument") as? String, let url = URL(string:s), url.isFileURL else {return nil}
    return url.resolvingSymlinksInPath()
}
func windows(_ app: Element) -> [Element] { attr(app,"AXWindows") as? [Element] ?? [] }
func textAreas(_ e: Element, depth:Int = 0) -> [Element] {
    if attr(e,"AXRole") as? String == "AXTextArea" { return [e] }
    if depth > 6 { return [] }
    return (attr(e,"AXChildren") as? [Element] ?? []).flatMap { textAreas($0,depth:depth+1) }
}
func writable(_ e: Element, _ key: String) -> Bool {
    var yes: DarwinBoolean = false
    return AXUIElementIsAttributeSettable(e,key as CFString,&yes) == .success && yes.boolValue
}
/// Only an owned test document or the exact Lab process and control. No general foreground fallback.
