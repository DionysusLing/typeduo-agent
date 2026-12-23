import Cocoa
enum DraftEditor {
    static func attributes(_ editor:Element,_ text:String)throws->NSAttributedString {
        var range=CFRange(location:0,length:text.utf16.count),v:CFTypeRef?
        guard let param=AXValueCreate(.cfRange,&range),
              AXUIElementCopyParameterizedAttributeValue(editor,"AXAttributedStringForRange" as CFString,param,&v) == .success,
              let value=v as? NSAttributedString,value.string.utf8.elementsEqual(text.utf8) else {throw Failure.contents}
        // Compare the accessible formatting, excluding transient spellcheck annotations.
        let result=NSMutableAttributedString(string:text)
        let keys:Set<String>=["AXFont","AXForegroundColor","AXBackgroundColor","AXUnderline","AXStrikethrough","AXLink","AXSuperscript"]
        var hasFont=false
        value.enumerateAttributes(in:NSRange(location:0,length:value.length)) {a,r,_ in
            if a.keys.contains(where:{$0.rawValue=="AXFont"}) {hasFont=true}
            result.setAttributes(a.filter{keys.contains($0.key.rawValue)},range:r)
        }
        try check(hasFont,.contents)
        return result
    }
}
