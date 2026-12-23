import Cocoa

// Scoped focus on explicit request only. No paste or global keys.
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
    // Original mode and minimized Safari require a complete toolbar.
    func controls(_ area:Element,requireFocus:Bool=true)throws->[Element] {
        var pending=[area],seen=Set<Element>(),found=[Bool:Element]()
        while let n=pending.popLast() {
            guard seen.insert(n).inserted else {continue}
            try check(seen.count<=3000,.size)
            let role=attr(n,"AXRole") as? String
            if role=="AXWebArea" && n != area {continue}
            if role=="AXTextArea" {
                if requireFocus && Self.classes(n).contains(className) {try check(attr(n,"AXFocused") as? Bool==true,.ambiguous)}
                continue
            }
            if role=="AXCheckBox" {
                let cls=Self.classes(n)
                for bold in [true,false] {
                    let label=quill ? (bold ? "bold":"italic") : (bold ? "Toggle strong style":"Toggle emphasis")
                    guard cls.contains(quill ? "ql-"+label:"ProseMirror-icon"),
                          Self.equal(n,"AXDescription",label) else {continue}
                    try check(found[bold]==nil && attr(n,"AXEnabled") as? Bool==true,.ambiguous)
                    found[bold]=n
                }
            }
            pending += Self.children(n) ?? []
        }
        guard let b=found[true],let i=found[false] else {throw Failure.target}
        return [b,i]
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
    // In Chrome a Quill line break from AXValue produces one additional
    // empty paragraph. Only accept layouts that can be represented exactly.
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
        let e=target.field,app=AXUIElementCreateApplication(run.processIdentifier)
        let background=Sharing.parallel
        let lines=body.components(separatedBy:"\n")
        let safari=browser=="Safari"
        let hinted=placeholder(e,safari)
        let initial=hinted ? attr(e,"AXValue") as? String:"\n"
        func vacant()->Bool {
            guard let initial,Self.equal(e,"AXValue",initial) else {return false}
            return hinted ? placeholder(e,safari):empty(e)
        }
        guard let area=target.area,run.isActive != background,!run.isHidden,vacant(),writable(e,"AXValue"),
              writable(e,"AXSelectedTextRange") else {throw Failure.target}
        let compact = !safari && lines.count>1
        if compact {
            try check(quill && lines.enumerated().allSatisfy{$0.offset.isMultiple(of:2) != $0.element.isEmpty},.contents)
        }
        let payload=compact ? lines.filter{!$0.isEmpty}.joined(separator:"\n"):body
        let raw=safari ? lines.joined(separator:"\n\n"):payload
        var indexed=payload
        func wireRange(_ mark:Mark)->NSRange {
            if safari && indexed.utf16.count != body.utf16.count {
                if style != "mixed" {return NSRange(location:0,length:indexed.utf16.count)}
                let prefix=(body as NSString).substring(to:mark.range.location)
                return NSRange(location:mark.range.location+prefix.filter{$0=="\n"}.count,length:mark.range.length)
            }
            if !compact {return mark.range}
            if style != "mixed" {return NSRange(location:0,length:payload.utf16.count)}
            let prefix=(body as NSString).substring(to:mark.range.location)
            return NSRange(location:mark.range.location-prefix.filter{$0=="\n"}.count/2,length:mark.range.length)
        }
        let toolbar = !acquire || attr(target.window,"AXMinimized") as? Bool==true
        let system=AXUIElementCreateSystemWide()
        let buttonCount=CGEventSource.counterForEventType(.combinedSessionState,eventType:.leftMouseDown)
        func stable()throws {
            try confirm()
            try check(run.isActive != background && (!background || windows(app)==[target.window]) &&
                      CGEventSource.counterForEventType(.combinedSessionState,eventType:.leftMouseDown)==buttonCount &&
                      CGEventSource.flagsState(.combinedSessionState).intersection([.maskCommand,.maskAlternate,.maskControl,.maskShift]).isEmpty &&
                      !CGEventSource.buttonState(.combinedSessionState,button:.left),.interrupted)
        }
        if acquire {
            if toolbar {_ = try controls(area,requireFocus:false)}
            out["step"]="focus"
            try stable()
            let wasFocused=attr(e,"AXFocused") as? Bool==true
            if !wasFocused {
                if let old=try? child(app,"AXFocusedUIElement"),old != area {
                    var parent:Element?=old
                    for _ in 0..<32 {
                        guard let node=parent,node != area else {break}
                        parent=try? child(node,"AXParent")
                    }
                    try check(parent==area && !Self.equal(old,"AXSubrole","AXSecureTextField"),.target)
                    if let range=attr(old,"AXSelectedTextRange") {
                        var selection=CFRange()
                        try check(CFGetTypeID(range)==AXValueGetTypeID() &&
                                  AXValueGetValue(range as! AXValue,.cfRange,&selection) && selection.length==0,.selection)
                    }
                }
                try check(vacant() && ((background && safari) || writable(e,"AXFocused")),.target)
                try stable()
                // Setting AXFocused activates Safari. A zero-length selection moves only its page caret.
                if background && safari {
                    var range=CFRange(location:0,length:0)
                    guard let v=AXValueCreate(.cfRange,&range),
                          AXUIElementSetAttributeValue(e,"AXSelectedTextRange" as CFString,v) == .success else {throw Failure.target}
                } else {
                    try check(AXUIElementSetAttributeValue(e,"AXFocused" as CFString,kCFBooleanTrue) == .success,.target)
                }
                try waitFor(.target,seconds:0.5){attr(e,"AXFocused") as? Bool==true}
                usleep(100000)
            }
            try stable()
            try check(vacant(),.target)
            out["focus"]=wasFocused ? "retained":"acquired"
        }
        let buttons=toolbar ? try controls(area):[]
        func bound()throws {
            try stable()
            let focused=try? child(app,"AXFocusedUIElement")
            let window=try? child(app,"AXFocusedWindow")
            guard let current=try? child(system,"AXFocusedApplication"),
                  (current==app) != background,run.isActive != background,attr(e,"AXFocused") as? Bool==true,
                  (focused==e || (background && safari && focused==nil)),
                  (window==target.window || (background && safari && window==nil)) else {throw Failure.interrupted}
        }
        func selection(_ r:NSRange)->Bool {
            var s=CFRange()
            guard let v=attr(e,"AXSelectedTextRange"),CFGetTypeID(v)==AXValueGetTypeID(),
                  AXValueGetValue(v as! AXValue,.cfRange,&s),s.location==r.location,s.length==r.length else {return false}
            if r.length==0 {return true}
            let word=(indexed as NSString).substring(with:r)
            if safari && lines.count>1 {
                return Self.marked(e,attr(e,"AXSelectedTextMarkerRange"))?.utf8.elementsEqual(word.utf8)==true
            }
            return Self.equal(e,"AXSelectedText",word)
        }
        var wanted=[UInt8](repeating:0,count:payload.utf16.count)
        func matches()->Bool {
            guard Self.equal(e,"AXValue",raw),!hinted || !placeholder(e,safari) else {return false}
            if safari {
                if lines.count>1 {
                    guard Self.paragraphs(e,lines),let markers=Self.markerText(e),
                          markers.utf8.elementsEqual(indexed.utf8) else {return false}
                }
                return Self.safari(e,indexed,wanted)
            }
            return compact ? Self.chromeQuill(e,lines,wanted):Self.chrome(e,body,wanted)
        }
        func select(_ r:NSRange)throws {
            try bound()
            try check(matches(),.contents)
            var s=CFRange(location:r.location,length:r.length)
            guard let val=AXValueCreate(.cfRange,&s),AXUIElementSetAttributeValue(e,"AXSelectedTextRange" as CFString,val) == .success else {throw Failure.selection}
            try waitFor(.selection,seconds:0.5){selection(r)}
            usleep(90000)
            try bound()
            try check(selection(r) && matches(),.selection)
        }
        try bound()
        // In Chrome the Quill caret follows its generated hint, while Tiptap
        // places it before the hint. Neither permits a nonempty selection.
        let start=hinted && quill && !safari ? (initial?.utf16.count ?? 0)-1:0
        try check(vacant() && selection(NSRange(location:start,length:0)),.target)
        out["dispatched"]="1";out["step"]="text"
        try check(AXUIElementSetAttributeValue(e,"AXValue" as CFString,payload as CFString) == .success,.host)
        if safari && lines.count>1 {
            try waitFor(.contents,seconds:0.8) {
                guard Self.equal(e,"AXValue",raw),Self.paragraphs(e,lines),let v=Self.markerText(e),
                      v.utf8.elementsEqual(body.utf8) || v.utf8.elementsEqual(raw.utf8) else {return false}
                indexed=v
                return true
            }
            wanted=Array(repeating:0,count:indexed.utf16.count)
        }
        try waitFor(.contents,seconds:0.8,matches)
        usleep(110000)
        for mark in marks {
            let span=wireRange(mark)
            out["step"]="selection"
            try select(span)
            if toolbar {try check(try controls(area)==buttons,.target)}
            try bound()
            try check(selection(span) && matches(),.selection)
            out["step"]="format"
            if background && safari && toolbar {
                // Minimized WebKit has no key window. Press only its bound toolbar control.
                try check(AXUIElementPerformAction(buttons[mark.bold ? 0:1],kAXPressAction as CFString) == .success,.host)
            } else {
                guard let down=CGEvent(keyboardEventSource:nil,virtualKey:mark.bold ? 11:34,keyDown:true),
                      let up=CGEvent(keyboardEventSource:nil,virtualKey:mark.bold ? 11:34,keyDown:false) else {throw Failure.host}
                down.flags=[.maskCommand];up.flags=[.maskCommand]
                down.postToPid(run.processIdentifier);up.postToPid(run.processIdentifier)
            }
            for i in span.location..<NSMaxRange(span) {wanted[i]=mark.bold ? 1:2}
            try waitFor(.contents,seconds:0.8,matches)
            try bound()
            try check(selection(span),.selection)
        }
        out["step"]="caret"
        let end=NSRange(location:wanted.count,length:0)
        try select(end)
        out["step"]="read"
        for delay:useconds_t in [65000,240000] {
            usleep(delay)
            try bound()
            try check(matches() && selection(end),.contents)
        }
        out["evidence"]=browser=="Chrome" ? "accessibility-structure":"accessibility-font"
        out["paragraphs"]=String(lines.count)
        out["caretUTF16"]=String(wanted.count)
        out["format"]="verified";out["editor"]=editor;out["style"]=style
    }
}
