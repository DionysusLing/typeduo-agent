import Foundation

// JSON-RPC over stdio. Support clients negotiating the 2024/2025 MCP protocol.
enum MCP {
    typealias Object=[String:Any]
    static let versions=["2025-11-25","2025-06-18","2025-03-26","2024-11-05"]
    static let sample="create_practice",write="verified_input",receipt="input_receipt"
    static func tool(_ read:Bool)->Object {
        var fields: [String:Object]=[:]
        func add(_ name:String,_ description:String,_ choices:[String]=[]) {
            var prop:Object=["type":"string","description":description]
            if !choices.isEmpty {prop["enum"]=choices}
            fields[name]=prop
        }
        add("device","Default local. Only use paired when explicitly targeting the single paired remote Mac.",["local","paired"])
        add("id",read ? "Original uppercase UUID, same device.":"Optional new uppercase UUID for deduplication. Never reissue an uncertain write.")
        if !read {
            add("app","Already open target macOS app.",["TextEdit","CotEditor","Chrome","Safari"])
            add("action","compose for an empty web field. replace replaces one anchor. Other operations are for plain text documents.",["empty","end","before","after","replace","compose"])
            add("text","Exact non-sensitive text, retain line breaks.")
            add("scope","Default front. Use background only on explicit request.",["front","background"])
            add("name","Bare .txt filename in the dedicated Documents folder, TextEdit only. Required for paired empty.")
            add("path","Absolute path of an already open local document. Cannot combine with name.")
            add("anchor","Unique exact text for before, after or replace.")
            add("url","Exact trusted open HTTPS URL without query or credentials. HTTP loopback for tests only.")
            add("field","Unique label or ID. Omit only for a unique formatted editor.")
            add("style","Rich text requires a prepared TypeDuo 2 page port for Quill or ProseMirror. Never fall back to plain input. mixed requires at least one marked span.",["bold","italic","mixed"])
            add("bold","Unique single-paragraph bold span in mixed text.")
            add("italic","Unique non-overlapping italic span in mixed text.")
            add("verifySave","Only if authorized to reopen the same safe draft URL in front. No cloud proof.",["reopen"])
        }
        let schema:Object=["type":"object","properties":fields,"additionalProperties":false,
                           "required":read ? ["id"]:["app","action","text"]]
        let description=read ? "Check an original TypeDuo receipt without resubmitting. Unknown means stop." :
            "Enter and verify authorized non-sensitive text in a front or background Mac TextEdit or CotEditor document (include its exact path) or empty Chrome or Safari field (include url). Use scope background only on request. No clipboard or send. Only verified is success. Stop on refusal or uncertainty. 前台或后台填写已打开的文稿或网页空框并核验。后台使用 scope=background。"
        return ["name":read ? receipt:write,"description":description,"inputSchema":schema,
                "annotations":["readOnlyHint":read,"destructiveHint":!read,"idempotentHint":read,"openWorldHint":!read]]
    }
    static let practiceTool:Object=[
        "name":sample,
        "description":"Create and verify one new private Practice RTF on this Mac. 私人练习稿・練習用書類. Only when explicitly asked. Example: Lake.rtf, text 'Forest Rain', bold 'Forest', italic 'Rain'. Include .rtf and every requested style. No overwrite. No external editing. Stop on refusal. Read the receipt on uncertainty.",
        "inputSchema":["type":"object","required":["name","text"],"additionalProperties":false,
                       "properties":[
                         "name":["type":"string","pattern":#"^[A-Za-z0-9][A-Za-z0-9_-]{0,63}\.rtf$"#,"description":"New ASCII filename including .rtf"],
                         "text":["type":"string","description":"Exact content"],
                         "bold":["type":"string","description":"Unique literal to bold"],
                         "italic":["type":"string","description":"Unique literal to italicize"],
                         "id":["type":"string","description":"Optional new uppercase UUID"]
                       ]] as Object,
        "annotations":["readOnlyHint":false,"destructiveHint":false,"idempotentHint":false,"openWorldHint":false]
    ]
    static func invoke(_ name:String,_ args:Packet)->Packet {
        let refused=["state":"refused","dispatched":"0","reason":"invalid_request"]
        if name==sample {
            guard Set(args.keys).isSubset(of:["name","text","bold","italic","id"]) else {return refused}
            var a=args
            a["app"]="Practice";a["action"]="empty"
            if a["bold"] != nil || a["italic"] != nil {a["style"]="mixed"}
            return Bridge.call(a,receipt:false)
        }
        guard args["app"] != "Practice" else {return refused}
        return Bridge.call(args,receipt:name==receipt)
    }
    static func run() {
        var ready=false
        while let line=readLine() {
            guard line.utf8.count<=512000,let req=(try? JSONSerialization.jsonObject(with:Data(line.utf8))) as? Object else {
                Beta.output(["jsonrpc":"2.0","id":NSNull(),"error":["code":-32700,"message":"Invalid JSON"]] as Object);continue
            }
            guard let id=req["id"],id is String || id is Int else {continue}
            var reply:Object=["jsonrpc":"2.0","id":id]
            let param=req["params"] as? Object ?? [:]
            func fail(_ code:Int,_ reason:String) {reply["error"]=["code":code,"message":reason] as Object}
            defer {Beta.output(reply)}
            guard req["jsonrpc"] as? String=="2.0",let method=req["method"] as? String else {fail(-32600,"Invalid request");continue}
            switch method {
            case "initialize":
                let version=param["protocolVersion"] as? String ?? ""
                reply["result"]=["protocolVersion":versions.contains(version) ? version:versions[0],
                    "serverInfo":["name":"typeduo","version":Bundle.main.object(forInfoDictionaryKey:"AgentVersion") as? String ?? "1.0.0-beta"],
                    "capabilities":["tools":["listChanged":false]]] as Object
                ready=true
            case "ping":reply["result"]=Object()
            case "tools/list" where ready:reply["result"]=["tools":[tool(false),tool(true),practiceTool]]
            case "tools/call" where ready:
                guard let name=param["name"] as? String,[write,receipt,sample].contains(name),
                      let args=param["arguments"] as? Packet else {fail(-32602,"Invalid tool or arguments");continue}
                let result=invoke(name,args)
                let value=String(decoding:try! JSONEncoder().encode(result),as:UTF8.self)
                reply["result"]=["content":[["type":"text","text":value]],"isError":result["state"] != "verified"] as Object
            default:fail(-32601,"Method not found")
            }
        }
    }
}
