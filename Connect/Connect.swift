import Cocoa
import Security

enum SetupError:String,Error {
    case signature="签名不匹配，已停止"
    case conflict="遇到不同版本或同名项目，已保留原件"
    case client="未找到受支持的已签名客户端"
    case command="客户端命令失败，请检查版本或管理策略"
    case disabled="插件已停用，请在客户端确认"
    case receipt="未能核对练习稿，请勿重复提交"
    case protocolError="工具未就绪，请检查安装"
}
enum Connect {
    #if LAB
    static let lab=true
    #else
    static let lab=false
    #endif
    static let fm=FileManager.default
    static let home=fm.homeDirectoryForCurrentUser
    static let storage=lab ? "TypeDuoConnectLab":"TypeDuoConnect"
    static let name=lab ? "TypeDuo Connect Lab":"TypeDuo Connect"
    static let apps=home.appendingPathComponent("Applications")
    static let target=apps.appendingPathComponent(name+".app")
    static let exe=target.appendingPathComponent("Contents/MacOS/TypeDuoConnect")
    // Launch Services can also translocate the copy in ~/Applications.
    // Accept that view only when the installed app is signed and identical.
    static var installed:Bool {
        let source=Bundle.main.bundleURL.resolvingSymlinksInPath()
        if source.path==target.path {return true}
        guard source.pathComponents.contains("AppTranslocation"),fm.fileExists(atPath:target.path)
        else {return false}
        do {
            try verify(target)
            return fm.contentsEqual(atPath:source.path,andPath:target.path)
        } catch {return false}
    }
    static let version=Bundle.main.object(forInfoDictionaryKey:"AgentVersion") as! String
    // A UI-only update must not require reinstalling an unchanged plugin.
    static let pluginVersion=Bundle.main.object(forInfoDictionaryKey:"PluginVersion") as! String
    static let profiles=Local.root.appendingPathComponent("Profiles")
    static let market=Local.root.appendingPathComponent("Marketplace")
    static let label=lab ? "typeduo-lab":"typeduo-connect"
    static let plugin="typeduo-input"
    static let pluginID=plugin+"@"+label
    static func trusted(_ url:URL,_ expression:String)->Bool {
        var requirement:SecRequirement?,code:SecStaticCode?
        guard SecRequirementCreateWithString(expression as CFString,[],&requirement)==0,
              SecStaticCodeCreateWithPath(url as CFURL,[],&code)==0,let code,let requirement else{return false}
        return SecStaticCodeCheckValidity(code,SecCSFlags(rawValue:kSecCSStrictValidate|kSecCSCheckAllArchitectures),requirement)==0
    }
    static func verify(_ url:URL)throws {
        var copy:SecStaticCode?, code:SecCode?,current:SecStaticCode?,req:SecRequirement?
        guard url.resolvingSymlinksInPath().path==url.path,
              SecCodeCopySelf([], &code)==0,let code,
              SecCodeCopyStaticCode(code,[],&current)==0,let current,
              SecCodeCopyDesignatedRequirement(current,[],&req)==0,let req,
              SecStaticCodeCheckValidity(current,[],req)==0,
              SecStaticCodeCreateWithPath(url as CFURL,[],&copy)==0,let copy,
              SecStaticCodeCheckValidity(copy,SecCSFlags(rawValue:kSecCSStrictValidate|kSecCSCheckAllArchitectures),req)==0
        else {throw SetupError.signature}
    }
    static func install()throws {
        try fm.createDirectory(at:apps,withIntermediateDirectories:true)
        let attrs=try fm.attributesOfItem(atPath:apps.path)
        guard apps.resolvingSymlinksInPath().path==apps.path,
              attrs[.ownerAccountID] as? UInt32==getuid(),
              (attrs[.posixPermissions] as? Int ?? 511)&0o022==0 else {throw SetupError.conflict}
        // Gatekeeper can launch the signed bundle from /private/var, which
        // Foundation canonicalizes to /var. Resolve only the running source.
        let source=Bundle.main.bundleURL.resolvingSymlinksInPath()
        try verify(source)
        var previous:URL?
        if fm.fileExists(atPath:target.path) {
            try verify(target)
            if fm.contentsEqual(atPath:source.path,andPath:target.path) {return}
            let old=target.appendingPathComponent("Contents/Info.plist")
            guard let meta=try PropertyListSerialization.propertyList(from:Data(contentsOf:old),format:nil) as? [String:Any],
                  meta["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  let tag=meta["CFBundleVersion"] as? String,let number=Int(tag),number>0,
                  let next=Int(Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""),
                  next>number,
                  !NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier!).contains(where:{$0.processIdentifier != getpid()})
            else {throw SetupError.conflict}
            previous=Local.root.appendingPathComponent("Backup-\(number).app")
            guard !fm.fileExists(atPath:previous!.path) else {throw SetupError.conflict}
        }
        let tmp=previous ?? apps.appendingPathComponent(".typeduo-"+UUID().uuidString+".app")
        try fm.copyItem(at:source,to:tmp)
        // A successful swap leaves the previous signed copy at its backup path.
        var swapped=false
        defer {if !swapped {try? fm.removeItem(at:tmp)}}
        try verify(tmp)
        guard renamex_np(tmp.path,target.path,UInt32(previous == nil ? RENAME_EXCL:RENAME_SWAP))==0 else {throw SetupError.conflict}
        swapped=true
        try verify(target)
    }
    static func privateDir(_ url:URL)throws {
        try fm.createDirectory(at:url,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let attr=try fm.attributesOfItem(atPath:url.path)
        guard url.resolvingSymlinksInPath().path==url.path,
              attr[.ownerAccountID] as? UInt32==getuid(),
              (attr[.posixPermissions] as? Int ?? 511)&0o077==0 else {throw SetupError.conflict}
    }
    // Build from signed resources. No shell expansion or dependencies at runtime.
    static func setupMarket()throws {
        guard installed else {throw SetupError.signature}
        try verify(target)
        let stage=Local.root.appendingPathComponent(UUID().uuidString)
        try privateDir(stage)
        defer {try? fm.removeItem(at:stage)}
        let path="plugins/"+plugin
        let author=["name":"TypeDuo"]
        let text="Enter and verify exact text in open Mac documents and web editors. No clipboard or sending."
        func put(_ file:String,_ o:[String:Any])throws {
            let dest=stage.appendingPathComponent(file)
            try privateDir(dest.deletingLastPathComponent())
            try JSONSerialization.data(withJSONObject:o,options:[.prettyPrinted,.sortedKeys]).write(to:dest,options:.withoutOverwriting)
        }
        try put(".agents/plugins/marketplace.json",["name":label,"interface":["displayName":name],
            "plugins":[["name":plugin,"source":["source":"local","path":"./"+path],"category":"Productivity",
                        "policy":["installation":"AVAILABLE","authentication":"ON_INSTALL"]]]])
        try put(".claude-plugin/marketplace.json",["name":label,"owner":author,
            "plugins":[["name":plugin,"source":"./"+path,"description":text]]])
        let common:[String:Any]=["name":plugin,"version":pluginVersion,"author":author,"description":text,"license":"Apache-2.0"]
        try put(path+"/.claude-plugin/plugin.json",common)
        var meta=common
        meta["skills"]="./skills/"
        meta["mcpServers"]="./.mcp.json"
        meta["interface"]=["displayName":"TypeDuo Agent","shortDescription":text,"category":"Productivity"]
        try put(path+"/.codex-plugin/plugin.json",meta)
        try put(path+"/.mcp.json",["mcpServers":["typeduo_input":["command":exe.path,"args":["--mcp"]]]])
        let skills=stage.appendingPathComponent(path+"/skills/fill-and-verify-mac-text")
        try privateDir(skills)
        try fm.copyItem(at:Bundle.main.resourceURL!.appendingPathComponent("SKILL.md"),to:skills.appendingPathComponent("SKILL.md"))
        if fm.fileExists(atPath:market.path) {
            try privateDir(market)
            guard fm.contentsEqual(atPath:market.path,andPath:stage.path) else {throw SetupError.conflict}
        } else {try fm.moveItem(at:stage,to:market)}
    }
}
