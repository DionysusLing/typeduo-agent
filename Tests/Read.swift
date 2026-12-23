import Cocoa
import CryptoKit
import Carbon

func ax(_ e:AXUIElement,_ k:String)->CFTypeRef? {
    var v:CFTypeRef?
    return AXUIElementCopyAttributeValue(e,k as CFString,&v) == .success ? v:nil
}
func report(_ out:[String:String]) {
    print(String(decoding:try! JSONEncoder().encode(out),as:UTF8.self))
}
@main enum Read {
    static func main()throws {
        let args=CommandLine.arguments
        let id=NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let current=TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        let src=Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(current,kTISPropertyInputSourceID)).takeUnretainedValue() as String
        var out=["front":id,"clip":String(NSPasteboard.general.changeCount),"source":src]
        defer {report(out)}
        guard args.count==3 else {return}
        let file=URL(fileURLWithPath:args[2])
        guard file.lastPathComponent.hasPrefix("TDRun-"),file.pathExtension=="txt",
              file.resolvingSymlinksInPath().path==args[2] else {return}
        let bundle=args[1]=="TextEdit" ? "com.apple.TextEdit":"com.coteditor.CotEditor"
        guard let app=NSRunningApplication.runningApplications(withBundleIdentifier:bundle).first else {return}
        let ui=AXUIElementCreateApplication(app.processIdentifier)
        guard let wins=ax(ui,"AXWindows") as? [AXUIElement] else {return}
        let found=wins.filter {w in
            guard let doc=ax(w,"AXDocument") as? String else {return false}
            return URL(string:doc)?.resolvingSymlinksInPath().path==args[2]
        }
        guard found.count==1,let win=found.first else {return}
        var queue=[win],areas=[AXUIElement]()
        while let node=queue.popLast() {
            if ax(node,"AXRole") as? String=="AXTextArea" {areas.append(node)}
            else {queue += ax(node,"AXChildren") as? [AXUIElement] ?? []}
        }
        guard areas.count==1,let field=areas.first,let value=ax(field,"AXValue") as? String else {return}
        out["hash"]=SHA256.hash(data:Data(value.utf8)).map{String(format:"%02x",$0)}.joined()
        out["size"]=String(value.utf8.count)
    }
}
