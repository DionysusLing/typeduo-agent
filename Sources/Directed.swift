import Cocoa

// Bind one exact document or top-level web area. Only BrowserRich uses format shortcuts.
enum Directed {
    struct Target {
        let window:Element, field:Element, area:Element?
        func same(_ t:Target)->Bool {window==t.window && field==t.field && area==t.area}
    }
    static func locate(_ app:Element,_ url:String,_ label:String,_ editorClass:String?=nil)throws->Target {
        var matches=[Target](),pages=0,budget=4500
        for w in windows(app) {
            var pending:[(Element,Element?)]=[(w,nil)],seen=Set<Element>()
            while let (n,page)=pending.popLast() {
                if !seen.insert(n).inserted {continue}
                budget-=1
                try check(budget>0,.size)
                guard let role=attr(n,"AXRole") as? String else {throw Failure.target}
                var scope=page
                if role=="AXWebArea" {
                    let raw=attr(n,"AXURL")
                    guard page==nil,let s=(raw as? URL)?.absoluteString ?? (raw as? String),
                          s.utf8.elementsEqual(url.utf8) else {continue}
                    scope=n
                    pages+=1
                }
                if let scope,role=="AXTextArea" || role=="AXTextField" {
                    let labels=["AXDOMIdentifier","AXTitle","AXDescription","AXPlaceholderValue"].compactMap{attr(n,$0) as? String}
                    var byClass=false
                    if let editorClass {
                        guard role=="AXTextArea" else {continue}
                        if editorClass=="auto" {
                            // Count all multiline candidates before testing engine or vacancy.
                            byClass=label=="@unique-rich"
                        } else {
                            guard BrowserRich.classes(n).contains(editorClass) else {continue}
                            byClass=label=="."+editorClass
                        }
                    }
                    if byClass || labels.contains(where:{$0.utf8.elementsEqual(label.utf8)}) {
                        let sensitive="password|passcode|pwd|otp|one.time|verification.code|credit.card|cvv|cvc|security.code|secret|token|密码|密碼|验证码|卡号|暗証|パスワード"
                        try check(labels.joined(separator:" ").range(of:sensitive,options:[.caseInsensitive,.regularExpression])==nil,.permission)
                        matches.append(Target(window:w,field:n,area:scope))
                    }
                    continue
                }
                pending += (attr(n,"AXChildren") as? [Element] ?? []).map{($0,scope)}
            }
        }
        guard pages==1,matches.count==1,let t=matches.first else {throw Failure.ambiguous}
        return t
    }
    static func inode(_ path:String,_ app:String)throws->NSNumber {
        let url=URL(fileURLWithPath:path),home=FileManager.default.homeDirectoryForCurrentUser.path+"/"
        guard path.hasPrefix(home),!path.contains("/."),!path.contains("//"),!path.contains("/../"),
              path==url.resolvingSymlinksInPath().path,!path.hasPrefix(home+"Library/") || url.deletingLastPathComponent()==Local.root.appendingPathComponent("Documents",isDirectory:true),
              (app=="TextEdit" ? ["txt","rtf"] : ["txt","md","markdown","csv","tsv"]).contains(url.pathExtension.lowercased()),
              let a=try? FileManager.default.attributesOfItem(atPath:path),
              a[.ownerAccountID] as? UInt32==getuid(),a[.type] as? FileAttributeType == .typeRegular,
              a[.referenceCount] as? Int==1,(a[.size] as? Int ?? Int.max)<=1048576,
              let id=a[.systemFileNumber] as? NSNumber else {throw Failure.file}
        return id
    }
    static func enter(_ q:Message,_ out:inout Message,allowed:()->Bool)throws {
        let hosts=["TextEdit":("com.apple.TextEdit","/System/Applications/TextEdit.app"),
                   "CotEditor":("com.coteditor.CotEditor","/Applications/CotEditor.app"),
                   "Safari":("com.apple.Safari","/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"),
                   "Chrome":("com.google.Chrome","/Applications/Google Chrome.app")]
        guard let name=q["app"],let (id,bundle)=hosts[name],let body=q["body"],let op=q["position"],
              (1...65536).contains(body.utf8.count),!body.utf8.contains(0),
              let front=NSWorkspace.shared.frontmostApplication else {throw Failure.contents}
        let web=name=="Chrome" || name=="Safari",key=q["anchor"] ?? ""
        var keys:Set<String>=["mode","app","body","position","id"]
        if ["replace","before","after"].contains(op) {
            keys.insert("anchor")
            try check((1...1024).contains(key.utf8.count) && !key.utf8.contains(0),.contents)
        }
        let path=q["path"] ?? "",url=q["url"] ?? "",label=q["field"] ?? ""
        var ui=try BrowserRich(q,body)
        let automatic=ui?.editor=="auto"
        let page=ui==nil ? try PageReceipt(q,label):nil
        let rich=path.lowercased().hasSuffix(".rtf")
        if web {
            keys.formUnion(["url","field"])
            if page != nil || ui != nil {keys.formUnion(["editor","style"])}
            if ui != nil && q["focus"]=="acquire" {keys.insert("focus")}
            if q["verifySave"] != nil {
                try check(ui != nil && q["verifySave"]=="reopen" && !Sharing.parallel,.contents)
                keys.insert("verifySave")
            }
            if ui?.style=="mixed" {keys.formUnion(["bold","italic"].filter{q[$0] != nil})}
            guard op=="compose",let u=URLComponents(string:url),let host=u.host,!host.isEmpty,
                  u.scheme=="https" || (u.scheme=="http" && host=="127.0.0.1"),
                  u.user==nil,u.password==nil,u.fragment?.isEmpty != true,url.utf8.count<=4096,
                  (1...256).contains(label.utf8.count),
                  !body.unicodeScalars.contains(where:{$0.properties.generalCategory == .control && $0.value != 10})
            else {throw Failure.contents}
        } else {
            keys.insert("path")
            try check(op=="replace" || (!rich && ["empty","end","before","after"].contains(op)),.contents)
        }
        try check(keys==Set(q.keys),.contents)
        let deadline=ProcessInfo.processInfo.systemUptime+9
        let fileID=web ? nil:try inode(path,name)
        try check(ProcessInfo.processInfo.systemUptime<deadline,.timeout)
        let runs=NSRunningApplication.runningApplications(withBundleIdentifier:id)
        guard runs.count==1,let run=runs.first,run.bundleURL?.resolvingSymlinksInPath().path==bundle else {throw Failure.host}
        let app=AXUIElementCreateApplication(run.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.45)
        let clip=NSPasteboard.general.changeCount,rev=inputRevision()
        var submitted=false,atomicSave=false
        func bind()throws->Target {
            if web {
                let t=try locate(app,url,page?.port ?? label,automatic ? "auto":ui?.className)
                if automatic {
                    let engine=try BrowserRich.detect(t.field)
                    if ui?.editor=="auto" {ui?.editor=engine}
                    try check(ui?.editor==engine,.target)
                }
                return t
            }
            if try inode(path,name) != fileID {
                // NSDocument can atomically save during verification. Only the
                // original AX window and editor, at the same path, can pass.
                try check(submitted,.file)
                atomicSave=true
            }
            let ws=windows(app).filter{document($0)?.path==path}
            guard ws.count==1,let w=ws.first else {throw Failure.target}
            let areas=textAreas(w)
            guard areas.count==1,let field=areas.first else {throw Failure.ambiguous}
            return Target(window:w,field:field,area:nil)
        }
        out["step"]="locate"
        let target=try bind(),w=target.window,e=target.field
        let active=try? child(app,"AXFocusedWindow")
        if run==front && active==nil {throw Failure.host}
        let background=front != run || active != w
        try check(Sharing.parallel == background,.host)
        let mini=attr(w,"AXMinimized") as? Bool
        func browserReady()->Bool {
            guard !run.isHidden,let mini else {return false}
            if !mini {return true}
            return Sharing.parallel && run != front && !run.isActive &&
                (page != nil || name=="Safari") && (active==nil || active==w) && windows(app)==[w]
        }
        if web {try check(browserReady(),.target)}
        out["app"]=name
        out["scope"]=(background ? "background-":"front-")+(web ? "web":"document")
        out["minimized"]=mini==true ? "yes":"no"
        func confirm()throws {
            try check(try target.same(bind()),.target)
            guard !run.isTerminated,(!web || browserReady()),allowed(),Local.enabled,Local.unlocked(),NSWorkspace.shared.frontmostApplication==front,
                  (try? child(app,"AXFocusedWindow"))==active,attr(w,"AXMinimized") as? Bool==mini,
                  attr(w,"AXModal") as? Bool != true,attr(e,"AXSubrole") as? String != "AXSecureTextField",
                  (attr(e,"AXEnabled") as? Bool ?? !web),attr(e,"AXReadOnly") as? Bool != true,
                  attr(e,"AXEditable") as? Bool != false,NSPasteboard.general.changeCount==clip,
                  background || inputRevision()==rev,ProcessInfo.processInfo.systemUptime<deadline else {throw Failure.interrupted}
        }
        func equals(_ expected:String)->Bool {
            (attr(e,"AXValue") as? String)?.utf8.elementsEqual(expected.utf8)==true
        }
        out["step"]="preflight"
        try confirm()
        if let ui {
            try check(web && (Sharing.parallel ? front != run : (!background && mini==false)),.target)
            if automatic {out["detected"]=ui.editor}
            try ui.apply(target,name,run,body,confirm,&out)
            if q["verifySave"]=="reopen" {
                out["persistence"]="unconfirmed"
                // Verification never re-dispatches the request or refreshes the original draft.
                usleep(850000)
                if (try? confirm()) != nil {
                    out["persistence"]=ui.reopen(url,run,target,body,bind,rev,clip)
                }
            }
        } else if web {
            guard writable(e,"AXValue"),equals(""),attr(e,"AXRole") as? String=="AXTextArea" || !body.contains("\n") else {throw Failure.contents}
            // WebKit may apply AXValue to its focused field regardless of the recipient.
            func webFocus()->Bool {
                if name != "Safari" {return page==nil || attr(e,"AXFocused") as? Bool==true}
                guard attr(e,"AXFocused") as? Bool==true,
                      mini==true || (active==w && attr(w,"AXMain") as? Bool==true) else {return false}
                if let focused=try? child(app,"AXFocusedUIElement") {return focused==e}
                // Inactive WebKit exposes the document focus but no app-wide focus.
                return run != front && !run.isActive
            }
            if !webFocus() && !background && page==nil {
                try check(AXUIElementSetAttributeValue(e,"AXFocused" as CFString,kCFBooleanTrue) == .success,.target)
                try waitFor(.target,seconds:0.6,webFocus)
            }
            let receipt=try page?.prepare(w,e,name,body)
            let payload=receipt?.0 ?? body
            let ready=receipt?.1 ?? {true}
            let matches=receipt?.2 ?? {equals(body)}
            try confirm()
            try check(equals("") && webFocus() && ready(),.target)
            out["dispatched"]="1"
            try check(AXUIElementSetAttributeValue(e,"AXValue" as CFString,payload as CFString) == .success,.host)
            out["step"]="read"
            try waitFor(.contents,seconds:page==nil ? 0.8:3,matches)
            for delay:useconds_t in [45000,180000] {
                usleep(delay)
                try confirm()
                try check(matches() && webFocus(),.contents)
            }
        } else {
            try native(e,body,op,key,rich,confirm,{submitted=true},&out)
            if atomicSave {out["fileChanged"]="yes"}
        }
        if ui==nil {out["evidence"]=web ? "visible-text-only":"editor-and-caret"}
        if let page {
            out["evidence"]="page-model"
            out["editor"]=page.editor
            if page.editor=="prosemirror" {out["format"]="verified";out["style"]=page.style}
        }
        out.removeValue(forKey:"step")
        out["reads"]="2";out["state"]="verified";out["bytes"]=String(body.utf8.count)
    }
    static func native(_ e:Element,_ body:String,_ op:String,_ key:String,_ rich:Bool,
                       _ confirm:() throws -> Void,_ dispatched:()->Void,_ out:inout Message)throws {
        func selection()->NSRange? {
            var r=CFRange()
            guard let v=attr(e,"AXSelectedTextRange"),CFGetTypeID(v)==AXValueGetTypeID(),
                  AXValueGetValue(v as! AXValue,.cfRange,&r) else {return nil}
            return NSRange(location:r.location,length:r.length)
        }
        guard writable(e,"AXSelectedText"),writable(e,"AXSelectedTextRange"),
              let old=attr(e,"AXValue") as? String,old.utf8.count+body.utf8.count<=1048576,
              let original=selection(),original.length==0,Range(original,in:old) != nil else {throw Failure.selection}
        let pos:Position
        switch op {
        case "empty":pos = .empty
        case "end":pos = .end
        case "after":pos = .after(key)
        default:pos = .before(key)
        }
        let range=NSRange(location:try pos.offset(old),length:op=="replace" ? key.utf16.count:0)
        let expected=(old as NSString).replacingCharacters(in:range,with:body)
        let inserted=NSRange(location:range.location,length:body.utf16.count)
        try check(Range(range,in:old) != nil && Range(inserted,in:expected) != nil && !expected.utf8.elementsEqual(old.utf8),.contents)
        let style=rich ? try DraftEditor.attributes(e,old):nil
        let wanted=style.map{NSMutableAttributedString(attributedString:$0)}
        if let style {
            var span=NSRange()
            let a=style.attributes(at:range.location,longestEffectiveRange:&span,in:NSRange(location:0,length:style.length))
            try check(NSMaxRange(span)>=NSMaxRange(range),.contents)
            wanted?.replaceCharacters(in:range,with:NSAttributedString(string:body,attributes:a))
        }
        func validate(_ text:String,_ caret:NSRange,_ format:NSAttributedString?)throws {
            try confirm()
            try check((attr(e,"AXValue") as? String)?.utf8.elementsEqual(text.utf8)==true && selection()==caret,.selection)
            if let format {try check(try DraftEditor.attributes(e,text).isEqual(to:format),.contents)}
        }
        out["step"]="select"
        try validate(old,original,style)
        if range != original {
            var r=CFRange(location:range.location,length:range.length)
            guard let value=AXValueCreate(.cfRange,&r),AXUIElementSetAttributeValue(e,"AXSelectedTextRange" as CFString,value) == .success else {throw Failure.selection}
            try validate(old,range,style)
        }
        dispatched()
        out["dispatched"]="1"
        try check(AXUIElementSetAttributeValue(e,"AXSelectedText" as CFString,body as CFString) == .success,.host)
        out["step"]="read"
        for delay:useconds_t in [45000,120000] {
            usleep(delay)
            try validate(expected,NSRange(location:NSMaxRange(inserted),length:0),wanted)
        }
        if rich {out["format"]="verified"}
    }
}
