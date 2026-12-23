import Cocoa
import CryptoKit

// Text system only. Includes neither AI nor OS event synthesis, clipboard or external apps.
@main struct Native {
    static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let original=NSPasteboard.general.changeCount
        for n in [100,1000,10000,30000] {
            let body=String(String(repeating:"Alpha 日本語 ABC ",count:n).prefix(n))
            for rep in 0..<3 {
                for batch in (rep%2==1 ? [true,false]:[false,true]) {
                    autoreleasepool {
                        let box=NSTextView(frame:NSRect(x:0,y:0,width:640,height:440))
                        box.isRichText=false
                        box.allowsUndo=false
                        box.isContinuousSpellCheckingEnabled=false
                        let t=ProcessInfo.processInfo.systemUptime
                        if batch {box.insertText(body,replacementRange:NSRange(location:0,length:0))}
                        else {
                            var offset=0
                            for c in body {
                                let s=String(c)
                                box.insertText(s,replacementRange:NSRange(location:offset,length:0))
                                offset+=s.utf16.count
                            }
                        }
                        let ms=(ProcessInfo.processInfo.systemUptime-t)*1000
                        precondition(box.string.utf8.elementsEqual(body.utf8) && original==NSPasteboard.general.changeCount)
                        print(n,rep,batch ? "batch":"character",ms)
                        fflush(stdout)
                    }
                }
            }
        }
    }
}
