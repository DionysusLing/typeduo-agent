import Cocoa

// An opt-in page exposes a single-use textarea. A minimized Chromium AX tree
// can be stale even after a successful edit. Only trust a fresh page receipt.
struct PageReceipt {
    let label:String, editor:String, style:String

    init?(_ q:Message, _ field:String) throws {
        guard let kind=q["editor"] else {return nil}
        guard let format=q["style"],(kind=="plain" && format=="plain") ||
              (kind=="prosemirror" && ["plain","bold","italic"].contains(format)),
              field.range(of:#"^[A-Za-z][A-Za-z0-9_-]{0,63}$"#,options:.regularExpression) != nil
        else {throw Failure.contents}
        label=field;editor=kind;style=format
    }
    var port:String {"TypeDuo-"+label}
    func prepare(_ w:Element,_ e:Element,_ name:String,_ body:String)throws->(String,()->Bool,()->Bool) {
        let suffix=name=="Chrome" ? " - Google Chrome":""
        let prefix="TypeDuo 1 \(editor) \(label) "
        func title()->String {attr(w,"AXTitle") as? String ?? ""}
        let ready=title()
        let nonce=String(ready.dropFirst(prefix.count).prefix(32))
        guard ready==prefix+nonce+suffix,nonce.range(of:"^[0-9a-f]{32}$",options:.regularExpression) != nil,
              attr(e,"AXRole") as? String=="AXTextArea",attr(e,"AXDOMIdentifier") as? String==port else {throw Failure.target}
        let challenge=UUID().uuidString
        let digest=Write.sha([nonce,challenge,editor,label,style,body].joined(separator:"\n"))
        let packet=["nonce":nonce,"challenge":challenge,"editor":editor,"field":label,"style":style,"text":body]
        let wire=try JSONEncoder().encode(packet).base64EncodedString()
        return ("TD1."+wire+".end",{title()==ready},{title()=="TypeDuo 1 ok "+digest+suffix})
    }
}
