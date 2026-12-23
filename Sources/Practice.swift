import Cocoa

// A permission-free first run. This can create a new private sample only.
// It never reads an existing draft and is never a fallback for another app.
enum Practice {
    static let folder=Local.root.appendingPathComponent("Practice",isDirectory:true)
    static func validate(_ q:Packet)throws {
        guard let name=q["name"],name.range(of:#"\A[A-Za-z0-9][A-Za-z0-9_-]{0,63}\.rtf\z"#,options:.regularExpression) != nil,
              q["app"]=="Practice",q["position"]=="empty",let body=q["body"],
              (1...65536).contains(body.utf8.count),!body.unicodeScalars.contains(where:{$0.value<32 && $0.value != 10}),
              Set(q.keys).isSubset(of:["device","app","position","mode","body","id","name","style","bold","italic"])
        else {throw Failure.contents}
        let plain=q["style"]==nil
        if !plain { _=try format(q,body) }
        if q["style"] != "mixed" {try check(q["bold"]==nil && q["italic"]==nil,.contents)}
    }
    static func format(_ q:Packet,_ body:String)throws->BrowserRich? {
        if q["style"]==nil {return nil}
        var args=q
        args["editor"]="auto"
        return try BrowserRich(args,body)
    }
    static func create(_ q:Packet,_ out:inout Packet)throws {
        try validate(q)
        try check(!Sharing.parallel,.target)
        let text=q["body"]!,file=folder.appendingPathComponent(q["name"]!)
        let fm=FileManager.default
        try check(folder.resolvingSymlinksInPath().path==folder.path,.file)
        try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let attrs=try fm.attributesOfItem(atPath:folder.path)
        try check(folder.resolvingSymlinksInPath().path==folder.path && attrs[.ownerAccountID] as? UInt32==getuid() &&
                  (attrs[.posixPermissions] as? Int ?? 511)&0o077==0 && !fm.fileExists(atPath:file.path),.file)
        let marks=try format(q,text)?.marks ?? []
        let bytes=try mainSyncThrowing {
            let view=NSTextView(frame:NSRect(x:0,y:0,width:640,height:440))
            view.isRichText=true
            let regular=NSFont(name:"Helvetica",size:16)!
            let src=NSMutableAttributedString(string:text,attributes:[.font:regular])
            var wanted=Array(repeating:0,count:text.utf16.count)
            for mark in marks {
                let font=NSFontManager.shared.convert(regular,toHaveTrait:mark.bold ? .boldFontMask:.italicFontMask)
                src.addAttribute(.font,value:font,range:mark.range)
                for i in mark.range.location..<NSMaxRange(mark.range) {wanted[i]=mark.bold ? 1:2}
            }
            view.textStorage?.setAttributedString(src)
            func verify(_ doc:NSAttributedString)throws {
                try check(doc.string.utf8.elementsEqual(text.utf8),.contents)
                let units=Array(text.utf16)
                for i in 0..<doc.length where units[i] != 10 {
                    guard let font=doc.attribute(.font,at:i,effectiveRange:nil) as? NSFont else {throw Failure.contents}
                    let traits=NSFontManager.shared.traits(of:font)
                    let mask=(traits.contains(.boldFontMask) ? 1:0)+(traits.contains(.italicFontMask) ? 2:0)
                    try check(mask==wanted[i],.contents)
                }
            }
            let value=view.attributedString()
            try verify(value)
            // AppKit's RTF exporter composes decomposed accents. Use explicit
            // signed UTF-16 escapes for every unit including braces and slashes.
            var stream=#"{\rtf1\ansi\uc1{\fonttbl{\f0 Helvetica;}}\f0\fs32 "#
            var last=0
            for (i,unit) in text.utf16.enumerated() {
                let bits=wanted[i]
                if bits != last {
                    stream += bits==1 ? #"\b\i0 "# : bits==2 ? #"\b0\i "# : #"\b0\i0 "#
                    last=bits
                }
                stream += unit==10 ? "\\par\n" : "\\u"+String(Int16(bitPattern:unit))+"?"
            }
            let data=Data((stream+"}").utf8)
            try verify(NSAttributedString(data:data,options:[.documentType:NSAttributedString.DocumentType.rtf],documentAttributes:nil))
            return data
        }
        try check(Local.enabled && Local.unlocked(),.interrupted)
        out["dispatched"]="1"
        try bytes.write(to:file,options:.withoutOverwriting)
        try check(try Data(contentsOf:file)==bytes,.contents)
        out["app"]="Practice";out["state"]="verified";out["format"]="verified"
        out["evidence"]="private-rtf";out["reads"]="2"
        out["bytes"]=String(text.utf8.count);out["paragraphs"]=String(1+text.filter{$0=="\n"}.count)
    }
    static func mainSyncThrowing<T>(_ f:()throws->T)throws->T {
        if Thread.isMainThread {return try f()}
        return try DispatchQueue.main.sync(execute:f)
    }
}
