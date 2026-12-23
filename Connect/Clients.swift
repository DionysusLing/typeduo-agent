import Foundation

enum Client:String, CaseIterable {
    case codex="Codex",claude="Claude Code"
    var binary:URL? {
        let home=Connect.home.path
        var paths=[String]()
        switch self {
        case .codex:
            paths=["/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                   "/Applications/Codex.app/Contents/Resources/codex",home+"/.local/bin/codex","/opt/homebrew/bin/codex","/usr/local/bin/codex"]
        case .claude:
            paths=[home+"/.local/bin/claude","/opt/homebrew/bin/claude","/usr/local/bin/claude"]
            let dir=home+"/Library/Application Support/Claude/claude-code"
            let versions=(try? Connect.fm.contentsOfDirectory(atPath:dir)) ?? []
            for v in versions.sorted(by:{$0.compare($1,options:.numeric) == .orderedDescending}) {
                let folder=dir+"/"+v
                for hash in (try? Connect.fm.contentsOfDirectory(atPath:folder)) ?? [] {
                    paths.append(folder+"/"+hash+"/claude.app/Contents/MacOS/claude")
                }
            }
        }
        let team=self == .codex ? "2DC432GLL2":"Q6L2SF6YDW"
        let id=self == .codex ? "codex":"com.anthropic.claude-code"
        return paths.filter{Connect.fm.isExecutableFile(atPath:$0)}.map{URL(fileURLWithPath:$0).resolvingSymlinksInPath()}.first{
            Connect.trusted($0,"anchor apple generic and identifier \"\(id)\" and certificate leaf[subject.OU] = \"\(team)\"")
        }
    }

    typealias Item=[String:Any]
    // Honor explicit, existing client profiles. Never fall back to the daily
    // profile if a custom path is invalid.
    var configKey:String { self == .codex ? "CODEX_HOME":"CLAUDE_CONFIG_DIR" }
    var custom:String? { Connect.lab ? nil:ProcessInfo.processInfo.environment[configKey] }
    func connect(remove:Bool=false)throws {
        guard let bin=binary else {throw SetupError.client}
        let market=Connect.market, name=Connect.label, pid=Connect.pluginID
        let home=Connect.lab ? Connect.profiles : Connect.home
        if Connect.lab {
            try Connect.privateDir(home)
            for dir in ["codex","claude"] {try Connect.privateDir(home.appendingPathComponent(dir))}
        }
        var env=["HOME":home.path,"PATH":"/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin",
                 "DISABLE_TELEMETRY":"1","DISABLE_AUTOUPDATER":"1","CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC":"1",
                 "TMPDIR":NSTemporaryDirectory()]
        var base=home.appendingPathComponent(self == .codex ? (Connect.lab ? "codex":".codex") : (Connect.lab ? "claude":".claude"))
        if let path=custom {
            let dir=URL(fileURLWithPath:path)
            guard path.hasPrefix(home.path+"/"),dir.resolvingSymlinksInPath().path==path,
                  (try Connect.fm.attributesOfItem(atPath:path)[.type] as? FileAttributeType) == .typeDirectory,
                  (try Connect.fm.attributesOfItem(atPath:path)[.ownerAccountID] as? UInt32)==getuid()
            else {throw SetupError.conflict}
            base=dir
        }
        if Connect.lab || custom != nil {env[configKey]=base.path}
        // Claude's list can reflect stale known_marketplaces.json after a settings change.
        // Check the declared user source and deny an explicit opt-out before invoking its CLI.
        if self == .claude {
            let file=base.appendingPathComponent("settings.json")
            if Connect.fm.fileExists(atPath:file.path) {
                guard file.resolvingSymlinksInPath().path==file.path,
                      let obj=try JSONSerialization.jsonObject(with:Data(contentsOf:file)) as? Item else {throw SetupError.conflict}
                if let entry=(obj["extraKnownMarketplaces"] as? Item)?[name] {
                    guard let source=(entry as? Item)?["source"] as? Item,
                          source["source"] as? String=="directory",source["path"] as? String==market.path
                    else {throw SetupError.conflict}
                }
                if let enabled=(obj["enabledPlugins"] as? Item)?[pid] {
                    guard enabled as? Bool==true else {throw SetupError.disabled}
                }
            }
        }
        func run(_ args:[String])throws->Any {
            let data=try Connect.run(bin,["plugin"]+args+["--json"],env)
            return try JSONSerialization.jsonObject(with:data)
        }
        func list(_ catalog:Bool)throws->[Item] {
            let obj=try run(catalog ? ["marketplace","list"]:["list"])
            let data:Any?=self == .codex ? (obj as? Item)?[catalog ? "marketplaces":"installed"] : obj
            guard let entries=data as? [Item] else {throw SetupError.command}
            return entries
        }
        func hasMarket()throws->Bool {
            let hits=try list(true).filter{$0["name"] as? String==name}
            guard let hit=hits.first else {return false}
            guard hits.count==1,(hit[self == .codex ? "root":"path"] as? String)==market.path else {throw SetupError.conflict}
            return true
        }
        func present()throws->Bool {
            let hits=try list(false).filter{$0[self == .codex ? "pluginId":"id"] as? String==pid}
            guard let hit=hits.first else {return false}
            guard hits.count==1,hit["version"] as? String==Connect.pluginVersion else {throw SetupError.conflict}
            guard hit["enabled"] as? Bool==true else {throw SetupError.disabled}
            let origin=self == .codex ? (hit["source"] as? Item)?["path"] : hit["readFromFolder"]
            guard origin as? String==market.path+"/plugins/"+Connect.plugin else {throw SetupError.conflict}
            let cache=base.appendingPathComponent("plugins/cache/"+name+"/"+Connect.plugin+"/"+Connect.pluginVersion)
            guard cache.resolvingSymlinksInPath().path==cache.path,
                  Connect.fm.contentsEqual(atPath:cache.path,andPath:market.path+"/plugins/"+Connect.plugin)
            else {throw SetupError.conflict}
            return true
        }
        let scope=self == .codex ? []:["--scope","user"]
        let existing=try hasMarket()
        if try present() {
            guard existing else {throw SetupError.conflict}
            if remove {
                let args=self == .codex ? ["remove",pid]:["uninstall",pid,"--keep-data"]+scope
                _=try run(args)
                guard try !present() else {throw SetupError.command}
            }
            return
        }
        if remove {return}
        if !existing {
            _=try run(["marketplace","add",market.path]+scope)
            guard try hasMarket() else {throw SetupError.command}
        }
        _=try run([self == .codex ? "add":"install",pid]+scope)
        guard try present() else {throw SetupError.command}
    }
}

extension Connect {
    static func run(_ executable:URL,_ args:[String],_ env:Packet,input:Data?=nil)throws->Data {
        let process=Process()
        let out=Local.root.appendingPathComponent(UUID().uuidString)
        guard fm.createFile(atPath:out.path,contents:nil,attributes:[.posixPermissions:0o600]) else {throw SetupError.command}
        defer {try? fm.removeItem(at:out)}
        let file=try FileHandle(forWritingTo:out)
        defer {try? file.close()}
        let pipe=Pipe()
        process.standardOutput=file
        process.standardError=FileHandle.nullDevice
        process.standardInput=pipe
        process.currentDirectoryURL=Local.root
        process.environment=env
        process.executableURL=executable
        process.arguments=args
        try process.run()
        let deadline=ProcessInfo.processInfo.systemUptime+45
        defer {if process.isRunning { process.terminate() }}
        if let input { try pipe.fileHandleForWriting.write(contentsOf:input) }
        try pipe.fileHandleForWriting.close()
        while process.isRunning {
            guard ProcessInfo.processInfo.systemUptime<deadline else {throw SetupError.command}
            usleep(30000)
        }
        guard process.terminationStatus==0,try file.offset()<8*1024*1024 else {throw SetupError.command}
        return try Data(contentsOf:out)
    }
    static func sample()throws->String {
        try verify(target)
        let name="Hello-"+UUID().uuidString+".rtf",text="京都 · Hello · Café"
        let requests:[Client.Item]=[
            ["id":1,"method":"initialize","params":["protocolVersion":"2025-11-25","capabilities":[:],"clientInfo":["name":"setup","version":version]]],
            ["method":"notifications/initialized"],
            ["id":2,"method":"tools/list"],
            ["id":3,"method":"tools/call","params":["name":"create_practice","arguments":["name":name,"text":text,"bold":"Hello","italic":"Café"]]]]
        var data=Data()
        for var item in requests {
            item["jsonrpc"]="2.0"
            data.append(try JSONSerialization.data(withJSONObject:item));data.append(10)
        }
        let output=try run(exe,["--mcp"],["HOME":home.path,"PATH":"/usr/bin:/bin","TMPDIR":NSTemporaryDirectory()],input:data)
        let rows=try output.split(separator:10).map{try JSONSerialization.jsonObject(with:$0) as? Client.Item}
        guard rows.count==3,let r=rows[1]?["result"] as? Client.Item,let tools=r["tools"] as? [Client.Item],
              Set(tools.compactMap{$0["name"] as? String})==Set(["create_practice","input_receipt","verified_input"])
        else {throw SetupError.protocolError}
        guard let result=rows[2]?["result"] as? Client.Item,let content=result["content"] as? [Packet],
              let raw=content.first?["text"],let receipt=try? JSONDecoder().decode(Packet.self,from:Data(raw.utf8)),
              receipt["state"]=="verified",receipt["format"]=="verified",receipt["bytes"]==String(text.utf8.count),
              receipt["device"]=="local" else {throw SetupError.receipt}
        return name
    }
}
