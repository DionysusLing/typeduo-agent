import Cocoa
import CryptoKit
import ScreenCaptureKit

enum Write {
    static func sha(_ s:String) -> String {
        SHA256.hash(data:Data(s.utf8)).map { String(format:"%02x",$0) }.joined()
    }
}
func sha(_ s:String)->String { Write.sha(s) }

@main enum Beta {
    static let args=Array(CommandLine.arguments.dropFirst())
    static func output(_ obj:Any) {
        if let data=try? JSONSerialization.data(withJSONObject:obj,options:[.sortedKeys]) {
            FileHandle.standardOutput.write(data+Data([10]))
        }
    }
    static func status()->Packet {
        ["version":Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-",
         "state":Local.enabled ? "enabled":"paused","accessibility":AXIsProcessTrusted() ? "yes":"no",
         "screen":CGPreflightScreenCaptureAccess() ? "yes":"no",
         "paired":(try? AgentLink.peer()) != nil ? "yes":"no"]
    }
    static func main() {
        umask(0o077)
        signal(SIGPIPE,SIG_IGN)
        do {
            try Local.setup()
            if args==["--mcp"] {MCP.run();return}
            if args==["--write"] || args==["--receipt"] {
                guard let row=readLine(),row.utf8.count<=510000,
                      let a=try? JSONDecoder().decode(Packet.self,from:Data(row.utf8)) else {throw Failure.contents}
                output(Bridge.call(a,receipt:args==["--receipt"]));return
            }
            let app=NSApplication.shared
            app.setActivationPolicy(.accessory)
#if CONNECT
            if args.isEmpty { Welcome.show(); return }
#endif
            switch args.first {
            case "--status":output(status())
            case "--request":
                _=AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                RunLoop.current.run(until:Date().addingTimeInterval(1))
                output(status())
            case "--request-screen":_=CGRequestScreenCaptureAccess()
            case "--pause":try Data().write(to:Local.paused,options:.atomic);output(status())
            case "--resume":try FileManager.default.removeItem(at:Local.paused);output(status())
            case "--identity":output(["fingerprint":try AgentLink.identity().id])
            case "--pair":
                guard args.count==4 else { throw Failure.contents }
                try Remote.pair(args[1],args[2],args[3])
                output(["state":"paired"])
            case "--revoke":
                try FileManager.default.removeItem(at:AgentLink.pin)
                output(["state":"revoked"])
            case "--receive":
                let receiver=Receiver()
                try receiver.start()
                withExtendedLifetime(receiver) { app.run() }
            case "--run":
                Task.detached {
                    let response=await perform()
                    output(response)
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                }
                app.run()
            case nil:
                let state=status()
                let alert=NSAlert()
                alert.messageText="TypeDuo Agent Beta"
                alert.informativeText="辅助功能  \(AXIsProcessTrusted() ? "已授权":"未授权")\n本机输入  \(Local.enabled ? "启用":"暂停")\n配对  \(state["paired"]=="yes" ? "已建立":"无")\n\n仅在工具请求时操作指定的已打开文稿或网页。远端接收需另行启动。"
                alert.addButton(withTitle:"关闭")
                alert.addButton(withTitle:Local.enabled ? "暂停输入":"恢复输入")
                if !AXIsProcessTrusted() {alert.addButton(withTitle:"申请辅助功能")}
                app.activate()
                let result=alert.runModal()
                if result == .alertSecondButtonReturn {
                    if Local.enabled {try Data().write(to:Local.paused,options:.atomic)}
                    else {try FileManager.default.removeItem(at:Local.paused)}
                } else if result == .alertThirdButtonReturn {
                    _=AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                }
            default:throw Failure.contents
            }
        } catch {output(["state":"refused","reason":"setup_or_arguments"]);exit(1)}
    }
    static func perform()async->Packet {
        guard [["--run"],["--run","--background"],["--run","--lookup"]].contains(args),
              let row=readLine(),row.utf8.count<=510000,
              let input=try? JSONDecoder().decode(Packet.self,from:Data(row.utf8)),
              (input["scope"]=="background")==Sharing.parallel,
              let q=try? Bridge.prepare(input,receipt:args.contains("--lookup"))
        else {return ["state":"refused"]}
        var request=q
        let device=request.removeValue(forKey:"device") ?? ""
        let id=request["id"] ?? ""
        var response:Packet
        if device=="local" {response=Local.run(request)}
        else if device=="paired" {response=await Remote.deliver(request)}
        else {response=["state":"refused","reason":"pairing","dispatched":"0"]}
        response["id"]=id
        response["device"]=device
        return response
    }
}
