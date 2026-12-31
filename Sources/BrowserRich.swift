import Cocoa

// Only a prepared page port may receive the complete rich document.
struct BrowserRich {
    struct Mark {
        let range:NSRange
        let bold:Bool
    }
    var editor:String
    let style:String,marks:[Mark]
    let acquire:Bool
    var quill:Bool {editor=="quill-ui"}
    var className:String {quill ? "ql-editor":"ProseMirror"}

    init?(_ q:Message,_ body:String)throws {
        guard let kind=q["editor"],["quill-ui","prosemirror-ui","auto"].contains(kind) else {return nil}
        guard let format=q["style"],["bold","italic","mixed"].contains(format),
              body.utf16.count<=8192,!body.contains(where:{$0.isNewline && $0 != "\n"}),
              body.first != "\n",body.last != "\n",body.filter({$0=="\n"}).count<64,
              !body.isEmpty else {throw Failure.contents}
        acquire=kind=="auto" || q["focus"]=="acquire"
        var chosen=[Mark]()
        for name in ["bold","italic"] {
            guard let text=format=="mixed" ? q[name] : (format==name ? body:nil) else {continue}
            guard !text.isEmpty,text.first?.isWhitespace==false,text.last?.isWhitespace==false,
                  let r=body.range(of:text,options:.literal),
                  body.range(of:text,options:[.literal,.backwards])==r,
                  r.lowerBound.samePosition(in:body) != nil,r.upperBound.samePosition(in:body) != nil,
                  body[r].utf8.elementsEqual(text.utf8) else {throw Failure.ambiguous}
            if format=="mixed" {try check(!text.contains("\n"),.contents)}
            let span=NSRange(r,in:body)
            try check(chosen.allSatisfy{NSIntersectionRange($0.range,span).length==0},.ambiguous)
            chosen.append(Mark(range:span,bold:name=="bold"))
        }
        try check(!chosen.isEmpty,.contents)
        editor=kind;style=format;marks=chosen
    }
    static func detect(_ field:Element)throws->String {
        let c=Set(classes(field))
        let q=c.contains("ql-editor"),p=c.contains("ProseMirror")
        guard q != p else {throw Failure.target}
        return q ? "quill-ui":"prosemirror-ui"
    }
    static func classes(_ n:Element)->[String] {attr(n,"AXDOMClassList") as? [String] ?? []}
    static func children(_ n:Element)->[Element]? {attr(n,"AXChildren") as? [Element]}
    static func equal(_ n:Element,_ key:String,_ text:String)->Bool {
        (attr(n,key) as? String)?.utf8.elementsEqual(text.utf8)==true
    }
    // Generated hints occupy a separate group in Chromium and are omitted
    // from WebKit's AXValue. Require the editor's empty decorations as well.
    func placeholder(_ e:Element,_ safari:Bool)->Bool {
        guard acquire,let nodes=Self.children(e),let first=nodes.first else {return false}
        let hintNode:Element
        if quill {
            guard Self.classes(e).contains("ql-blank"),nodes.count==2,
                  Self.equal(nodes[1],"AXRole","AXGroup"),Self.equal(nodes[1],"AXSubrole","AXEmptyGroup"),
                  Self.children(nodes[1])?.isEmpty==true else {return false}
            hintNode=first
        } else {
            guard Self.classes(e).contains("tiptap"),nodes.count==1,Self.equal(first,"AXRole","AXGroup"),
                  Set(Self.classes(first)).isSuperset(of:["is-empty","is-editor-empty"]),
                  let inside=Self.children(first),inside.count==1 else {return false}
            hintNode=inside[0]
        }
        if safari {
            return Self.equal(e,"AXValue","\n") && Self.equal(hintNode,"AXRole","AXStaticText")
        }
        guard Self.equal(hintNode,"AXRole","AXGroup"),attr(hintNode,"AXSubrole")==nil,
              let children=Self.children(hintNode),children.count==1,let leaf=children.first,
              Self.equal(leaf,"AXRole","AXStaticText"),(attr(leaf,"AXNumberOfCharacters") as? Int)==0,
              let hint=attr(leaf,"AXValue") as? String,!hint.isEmpty,hint.utf16.count<=256,
              !hint.contains(where:{$0.isNewline}) else {return false}
        return Self.equal(e,"AXValue",hint+"\n")
    }
    func empty(_ e:Element)->Bool {
        guard Self.equal(e,"AXValue","\n"),let nodes=Self.children(e),nodes.count==1,
              Self.equal(nodes[0],"AXRole","AXGroup"),Self.equal(nodes[0],"AXSubrole","AXEmptyGroup"),
              Self.children(nodes[0])?.isEmpty==true else {return false}
        if !quill && (Sharing.parallel || acquire) {return Self.classes(e).contains("ProseMirror")}
        return Self.classes(e).contains(quill ? "ql-blank":"ProseMirror-focused")
    }
    // Compare the complete UTF-16 style map including all unmarked text.
    static func chrome(_ e:Element,_ body:String,_ wanted:[UInt8])->Bool {
        var actual=[UInt8](),text="",budget=128
        func walk(_ n:Element,_ depth:Int,_ flags:UInt8)->Bool {
            budget-=1
            guard budget>=0,depth<=6 else {return false}
            if equal(n,"AXRole","AXStaticText") {
                guard let s=attr(n,"AXValue") as? String,actual.count+s.utf16.count<=wanted.count else {return false}
                text+=s;actual+=Array(repeating:flags,count:s.utf16.count)
                return true
            }
            guard n==e || equal(n,"AXRole","AXGroup"),let nodes=children(n),!nodes.isEmpty else {return false}
            var next=flags
            switch attr(n,"AXSubrole") as? String {
            case "AXStrongStyleGroup": next |= 1
            case "AXEmphasisStyleGroup": next |= 2
            case nil,"AXUnknown":break
            default:return false
            }
            return nodes.allSatisfy{walk($0,depth+1,next)}
        }
        return walk(e,0,0) && actual==wanted && text.utf8.elementsEqual(body.utf8)
    }
    // Chromium omits blank paragraphs from AXValue but exposes them as empty groups.
    static func chromeQuill(_ e:Element,_ lines:[String],_ wanted:[UInt8])->Bool {
        guard let groups=children(e),groups.count==lines.count else {return false}
        var offset=0
        for (g,line) in zip(groups,lines) {
            guard equal(g,"AXRole","AXGroup") else {return false}
            if line.isEmpty {
                guard equal(g,"AXSubrole","AXEmptyGroup"),children(g)?.isEmpty==true else {return false}
            } else {
                let end=offset+line.utf16.count
                guard end<=wanted.count,chrome(g,line,Array(wanted[offset..<end])) else {return false}
                offset=end+1
            }
        }
        return offset==wanted.count+1
    }
    // WebKit's raw AXValue repeats paragraph separators. Selection and
    // font ranges follow text markers, which also depend on paragraph margins.
    static func marked(_ e:Element,_ marker:CFTypeRef?)->String? {
        var value:CFTypeRef?
        guard let marker,AXUIElementCopyParameterizedAttributeValue(e,"AXStringForTextMarkerRange" as CFString,marker,&value) == .success else {return nil}
        return value as? String
    }
    static func markerText(_ e:Element)->String? {
        var range:CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(e,"AXTextMarkerRangeForUIElement" as CFString,e,&range) == .success else {return nil}
        return marked(e,range)
    }
    static func paragraphs(_ e:Element,_ lines:[String])->Bool {
        guard let groups=children(e),groups.count==lines.count else {return false}
        for (group,line) in zip(groups,lines) {
            guard equal(group,"AXRole","AXGroup"),let nodes=children(group) else {return false}
            if line.isEmpty {
                guard equal(group,"AXSubrole","AXEmptyGroup"),nodes.isEmpty else {return false}
            } else {
                var text=""
                for node in nodes {
                    guard equal(node,"AXRole","AXStaticText"),let part=attr(node,"AXValue") as? String else {return false}
                    text+=part
                }
                guard text.utf8.elementsEqual(line.utf8) else {return false}
            }
        }
        return true
    }
    static func safari(_ e:Element,_ body:String,_ wanted:[UInt8])->Bool {
        guard let value=try? DraftEditor.attributes(e,body) else {return false}
        let units=Array(body.utf16)
        var valid=true
        value.enumerateAttribute(NSAttributedString.Key("AXFont"),in:NSRange(location:0,length:value.length)) {v,r,stop in
            guard let font=v as? [String:Any],font["AXFontName"] as? String != nil else {valid=false;stop.pointee=true;return}
            let bits:UInt8=(font["AXFontBold"] as? Bool==true ? 1:0) | (font["AXFontItalic"] as? Bool==true ? 2:0)
            if !(r.location..<NSMaxRange(r)).allSatisfy({units[$0]==10 || wanted[$0]==bits}) {valid=false;stop.pointee=true}
        }
        return valid
    }
    // A second document may use a different marker coordinate system. Rebuild
    // the entire style map from the requested text, independent of its caret.
    func persisted(_ e:Element,_ body:String,_ safari:Bool)->Bool {
        let lines=body.components(separatedBy:"\n")
        let compact = !safari && lines.count>1
        let raw=safari ? lines.joined(separator:"\n\n"):compact ? lines.filter{!$0.isEmpty}.joined(separator:"\n"):body
        guard Self.equal(e,"AXValue",raw),(try? Self.detect(e))==editor else {return false}
        var indexed=raw
        if safari && lines.count>1 {
            guard Self.paragraphs(e,lines),let text=Self.markerText(e),
                  text.utf8.elementsEqual(body.utf8) || text.utf8.elementsEqual(raw.utf8) else {return false}
            indexed=text
        }
        var mask=[UInt8](repeating:0,count:body.utf16.count)
        for m in marks {for i in m.range.location..<NSMaxRange(m.range) {mask[i]=m.bold ? 1:2}}
        if indexed.utf16.count != body.utf16.count {
            var flags=[UInt8](),offset=0
            for (n,line) in lines.enumerated() {
                let end=offset+line.utf16.count
                if !compact || !line.isEmpty {
                    if n>0 {flags += safari ? [0,0]:[0]}
                    flags += mask[offset..<end]
                }
                offset=end+1
            }
            mask=flags
        }
        guard mask.count==indexed.utf16.count else {return false}
        if safari {return Self.safari(e,indexed,mask)}
        return compact ? Self.chromeQuill(e,lines,mask):Self.chrome(e,body,mask)
    }
    func reopen(_ address:String,_ run:NSRunningApplication,_ original:Directed.Target,_ body:String,
                _ bind:()throws->Directed.Target,_ revision:[UInt32],_ clip:Int)->String {
        let unknown="unconfirmed"
        guard let url=URL(string:address),url.absoluteString.utf8.elementsEqual(address.utf8),
              let bundle=run.bundleURL else {return unknown}
        let safari=run.bundleIdentifier=="com.apple.Safari"
        let app=AXUIElementCreateApplication(run.processIdentifier)
        func stable()->Bool {
            !run.isTerminated && run.isActive && NSWorkspace.shared.frontmostApplication==run &&
            inputRevision()==revision && NSPasteboard.general.changeCount==clip && Local.enabled && Local.unlocked()
        }
        guard persisted(original.field,body,safari),stable(),(try? bind().same(original))==true,
              attr(original.field,"AXFocused") as? Bool==true else {return unknown}
        let config=NSWorkspace.OpenConfiguration()
        config.activates=false
        NSWorkspace.shared.open([url],withApplicationAt:bundle,configuration:config,completionHandler:nil)
        let deadline=ProcessInfo.processInfo.systemUptime+6
        var seen:Directed.Target?,first=0.0
        while ProcessInfo.processInfo.systemUptime<deadline {
            usleep(150000)
            guard stable() else {return unknown}
            guard let page=try? bind(),page.area != original.area,page.field != original.field,
                  (try? child(app,"AXFocusedWindow"))==page.window,
                  attr(page.window,"AXModal") as? Bool != true,attr(page.window,"AXMinimized") as? Bool==false,
                  !Self.equal(page.field,"AXSubrole","AXSecureTextField") else {
                if seen != nil {return unknown}
                continue
            }
            if let seen {
                guard seen.same(page) else {return unknown}
            } else {seen=page}
            if !persisted(page.field,body,safari) {first=0;continue}
            if first==0 {first=ProcessInfo.processInfo.systemUptime;continue}
            if ProcessInfo.processInfo.systemUptime-first>=0.45,
               (try? bind().same(page))==true,stable() {return "reopened-match"}
        }
        return unknown
    }
    func apply(_ target:Directed.Target,_ browser:String,_ run:NSRunningApplication,_ body:String,
               _ confirm:()throws->Void,_ out:inout Message)throws {
        let e=target.field, safari=browser=="Safari"
        let app=AXUIElementCreateApplication(run.processIdentifier)
        guard let area=target.area,let id=attr(e,"AXDOMIdentifier") as? String,
              id.range(of:"^[A-Za-z][A-Za-z0-9_-]{0,63}$",options:.regularExpression) != nil
        else {throw Failure.atomicEditorRequired}
        let prefix="TypeDuo2-"+id+"-"
        var pending=[area],seen=Set<Element>(),ports=[Element]()
        while let node=pending.popLast() {
            guard seen.insert(node).inserted else {continue}
            try check(seen.count<=4500,.size)
            if node != area && Self.equal(node,"AXRole","AXWebArea") {continue}
            if Self.equal(node,"AXRole","AXTextField"),
               let name=attr(node,"AXDOMIdentifier") as? String,name.hasPrefix(prefix),
               String(name.dropFirst(prefix.count)).range(of:"^[0-9a-f]{32}$",options:.regularExpression) != nil {
                ports.append(node)
            }
            pending += Self.children(node) ?? []
        }
        guard ports.count==1,let port=ports.first,let key=attr(port,"AXDOMIdentifier") as? String,
              Self.equal(port,"AXDescription","TypeDuo 2"), writable(port,"AXValue")
        else {throw Failure.atomicEditorRequired}
        let lines=body.components(separatedBy:"\n")
        if !safari && lines.count>1 {
            try check(quill && lines.enumerated().allSatisfy{$0.offset.isMultiple(of:2) != $0.element.isEmpty},.contents)
        }
        let runs=marks.map{[$0.range.location,$0.range.length,$0.bold ? 1:2]}
        let packet:[String:Any]=["port":key,"editor":editor,"text":body,"marks":runs]
        let wire="TD2."+(try JSONSerialization.data(withJSONObject:packet)).base64EncodedString()+".end"
        let rev=inputRevision()
        func focused(_ node:Element)->Bool {
            let current=try? child(app,"AXFocusedUIElement")
            return attr(node,"AXFocused") as? Bool==true &&
                (current==node || (Sharing.parallel && safari && current==nil))
        }
        func stable()throws {
            try confirm()
            try check(run.isActive != Sharing.parallel && !run.isHidden && rev==inputRevision() &&
                (!Sharing.parallel || windows(app)==[target.window]) &&
                CGEventSource.flagsState(.combinedSessionState).intersection([.maskCommand,.maskAlternate,.maskControl,.maskShift]).isEmpty &&
                !CGEventSource.buttonState(.combinedSessionState,button:.left),.interrupted)
        }
        try stable()
        try check(Self.equal(e,"AXDOMIdentifier",id) && (empty(e) || placeholder(e,safari)) && Self.equal(port,"AXDOMIdentifier",key) &&
                  Self.equal(port,"AXValue","") && !Self.equal(port,"AXSubrole","AXSecureTextField") &&
                  attr(port,"AXEnabled") as? Bool==true && focused(port),.target)
        out["step"]="atomic";out["dispatched"]="1"
        try check(AXUIElementSetAttributeValue(port,"AXValue" as CFString,wire as CFString) == .success,.host)
        out["step"]="read"
        func verified()->Bool {
            guard focused(e),persisted(e,body,safari),let value=attr(e,"AXSelectedTextRange"),
                  CFGetTypeID(value)==AXValueGetTypeID() else {return false}
            var caret=CFRange()
            let end:Int?
            if lines.count==1 {end=body.utf16.count}
            else if safari {end=Self.markerText(e)?.utf16.count}
            else {end=lines.filter{!$0.isEmpty}.joined(separator:"\n").utf16.count}
            guard AXValueGetValue(value as! AXValue,.cfRange,&caret),caret.length==0,caret.location==end else {return false}
            out["caretUTF16"]=String(caret.location)
            return true
        }
        try waitFor(.contents,seconds:1.5,verified)
        for delay:useconds_t in [65000,240000] {
            usleep(delay)
            try stable()
            try check(verified(),.contents)
        }
        out["evidence"]=safari ? "accessibility-font":"accessibility-structure"
        out["commit"]="atomic-port"
        out["paragraphs"]=String(lines.count)
        out["format"]="verified";out["editor"]=editor;out["style"]=style
    }
}
