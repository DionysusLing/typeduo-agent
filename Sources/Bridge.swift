import Foundation

// Start an independent LaunchServices instance so the caller never needs its own
// Accessibility entitlement. The one-use pipe carries the body only in memory.
enum Bridge {
    static func launch(_ q:Packet,_ receipt:Bool)throws->Packet {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent("typeduo-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        let pipe=dir.appendingPathComponent("input"), result=dir.appendingPathComponent("result")
        try check(mkfifo(pipe.path,0o600)==0,.transport)
        let fd=open(pipe.path,O_RDWR|O_NONBLOCK|O_NOFOLLOW)
        try check(fd>=0,.transport)
        defer {close(fd)}
        let p=Process()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/open")
        p.arguments=["-g","-n","-W","--stdin",pipe.path,"--stdout",result.path,Bundle.main.bundleURL.path,
                     "--args","--run"]+(receipt ? ["--lookup"]:q["scope"]=="background" ? ["--background"]:[])
        p.standardInput=FileHandle.nullDevice
        p.standardOutput=FileHandle.nullDevice
        try p.run()
        defer {if p.isRunning {p.terminate()}}
        let bytes=try JSONEncoder().encode(q)+Data([10])
        let start=ProcessInfo.processInfo.systemUptime
        try bytes.withUnsafeBytes { (b:UnsafeRawBufferPointer) in
            var offset=0
            while offset<b.count {
                try check(p.isRunning && ProcessInfo.processInfo.systemUptime-start<10,.transport)
                let n=Darwin.write(fd,b.baseAddress!.advanced(by:offset),b.count-offset)
                if n>0 {offset+=n}
                else if errno==EAGAIN || errno==EINTR {usleep(5000)}
                else {throw Failure.transport}
            }
        }
        while p.isRunning {
            try check(ProcessInfo.processInfo.systemUptime-start<36,.timeout)
            usleep(10000)
        }
        let response=try JSONDecoder().decode(Packet.self,from:Data(contentsOf:result))
        try check(p.terminationStatus==0 && response["id"]==q["id"] && response["device"]==q["device"],.transport)
        return response
    }

    static func document(_ name:String)throws->String {
        try check(!name.hasPrefix(".") && name.hasSuffix(".txt") && name.utf8.count<240 &&
                  !name.contains("/") && !name.contains(":") && !name.contains("\\") &&
                  !name.unicodeScalars.contains{[.control,.format].contains($0.properties.generalCategory)},.file)
        return Local.documents.appendingPathComponent(name).path
    }
    // Translate an external request once. No fallback to the active window.
    static func prepare(_ a:Packet,receipt:Bool)throws->Packet {
        let device=a["device"] ?? "local"
        let id=a["id"] ?? (receipt ? "":UUID().uuidString)
        try check(UUID(uuidString:id)?.uuidString==id && ["local","paired"].contains(device),.target)
        var q=["id":id,"device":device]
        var keys:Set<String>=["id","device"]
        if receipt {
            try check(Set(a.keys).isSubset(of:keys),.contents)
            q["op"]="receipt";return q
        }
        guard let body=a["text"],!body.isEmpty,body.utf8.count<=65536,!body.utf8.contains(0),
              let name=a["app"],let action=a["action"],["front","background"].contains(a["scope"] ?? "front")
        else {throw Failure.contents}
        keys.formUnion(["app","action","scope","text"])
        q["mode"]="direct";q["body"]=body;q["position"]=action;q["app"]=name
        if name=="Practice" {
            try check(device=="local" && a["scope"]==nil,.target)
            for key in ["name","style","bold","italic"] {keys.insert(key);q[key]=a[key]}
            try Practice.validate(q)
        } else if ["Chrome","Safari"].contains(name) {
            guard device=="local",action=="compose",let url=a["url"],!url.contains("\\"),
                  let parts=URLComponents(string:url),parts.user==nil,parts.password==nil,
                  parts.query==nil,parts.fragment==nil,parts.string==url,
                  parts.scheme=="https" || (parts.scheme=="http" && parts.host=="127.0.0.1"),
                  let host=parts.host,!host.isEmpty else {throw Failure.target}
            keys.formUnion(["url","field"])
            q["url"]=url
            if let style=a["style"] {
                keys.formUnion(["style","verifySave"])
                q["editor"]="auto";q["style"]=style
                if style=="mixed" {
                    keys.formUnion(["bold","italic"])
                    q["bold"]=a["bold"];q["italic"]=a["italic"]
                }
                q["field"]=a["field"] ?? "@unique-rich"
                if let verify=a["verifySave"] {
                    try check(verify=="reopen" && a["scope"] != "background",.contents)
                    q["verifySave"]=verify
                }
                guard try BrowserRich(q,body) != nil else {throw Failure.contents}
            } else {
                guard let label=a["field"],!body.contains("\n") else {throw Failure.contents}
                q["field"]=label
            }
            try check(q["field"]?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty==false,.target)
        } else {
            try check(["TextEdit","CotEditor"].contains(name) && ["empty","end","before","after","replace"].contains(action),.target)
            if let file=a["name"] {
                try check(name=="TextEdit",.target)
                keys.insert("name")
                let path=try document(file)
                if device=="paired" {
                    try check(action=="empty" && a["scope"] != "background",.contents)
                    q["name"]=file
                } else {q["path"]=path}
            } else {
                guard device=="local",let path=a["path"],path.hasPrefix("/") else {throw Failure.target}
                keys.insert("path");q["path"]=path
            }
            if ["before","after","replace"].contains(action) {
                guard let anchor=a["anchor"],!anchor.isEmpty else {throw Failure.contents}
                keys.insert("anchor");q["anchor"]=anchor
            }
        }
        try check(Set(a.keys).isSubset(of:keys),.contents)
        return q
    }
    static func call(_ a:Packet,receipt:Bool)->Packet {
        let q:Packet
        do {q=try prepare(a,receipt:receipt)}
        catch {return ["state":"refused","reason":"invalid_request","dispatched":"0"]}
        var input=a
        input["id"]=q["id"];input["device"]=q["device"]
        do {return try launch(input,receipt)}
        catch {return ["state":"unknown","reason":"transport","id":q["id"]!,"device":q["device"]!]}
    }
}
