import Cocoa
import Network

// A single, manually pinned partner. Only a visible receiving session can accept writes.
enum Remote {
    static func pair(_ ip:String,_ fingerprint:String,_ title:String)throws {
        try check(AgentLink.validIP(ip) && fingerprint.utf8.count==64 &&
                  fingerprint.utf8.allSatisfy{(48...57).contains($0) || (97...102).contains($0)} &&
                  !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && title.utf8.count<=160 &&
                  !title.unicodeScalars.contains{CharacterSet.controlCharacters.contains($0)},.contents)
        let own=try AgentLink.identity()
        try check(fingerprint != own.id,.target)
        let pin=["ip":ip,"fingerprint":fingerprint,"title":title]
        try JSONEncoder().encode(pin).write(to:AgentLink.pin,options:.withoutOverwriting)
        try check(try AgentLink.peer()==pin,.target)
    }

    static func deliver(_ q:Packet)async->Packet {
        var sent=false
        var step="pair"
        do {
            guard let id=q["id"],UUID(uuidString:id)?.uuidString==id,!Sharing.parallel,
                  Local.enabled,Local.unlocked() else {throw Failure.permission}
            let lookup=q["op"]=="receipt"
            if !lookup { _=try incoming(q) }
            let pin=try AgentLink.peer(),rev=inputRevision()
            step="sharing"
            let shared=try await Sharing.current()
            step="connect"
            let conn=NWConnection(host:NWEndpoint.Host(pin["ip"]!),port:AgentLink.port,
                                  using:AgentLink.parameters(try AgentLink.identity()))
            let w=Wire(conn,pin)
            defer {w.close()}
            do {try w.open()} catch {step="connect_"+w.openFailure;throw error}
            step="challenge"
            try w.send(["task":id,"op":"visual.challenge"])
            let challenge=try w.receive(timeout:4)
            guard let session=challenge["session"],let digest=challenge["digest"],
                  challenge["state"]=="challenge",UUID(uuidString:session) != nil else {throw Stop.challenge}
            let peer=Peer(session)
            step="visual"
            let (token,_)=try await peer.read(shared,id,digest,peer.now+1.8)
            try shared.validateFrame()
            try check(inputRevision()==rev && w.authorized && Local.enabled,.interrupted)
            step="confirm"
            try w.send(["task":id,"op":"visual.confirm","token":token,"session":session])
            let confirmed=try w.receive(timeout:3)
            try check(confirmed==["state":"visualMatch","task":id,"session":session],.target)
            try shared.validateFrame()
            try check(inputRevision()==rev && w.authorized && Local.enabled,.interrupted)
            step="delivery"
            sent=true
            try w.send(q)
            let response=try w.receive(timeout:12)
            try check(response["id"]==id && ["verified","unknown","refused"].contains(response["state"] ?? ""),.transport)
            if response["state"]=="verified" {
                try check(response["app"]=="TextEdit" && response["reads"]=="2" && response["dispatched"]=="1",.transport)
            }
            return response
        } catch {
            let detail=(error as? Stop)?.rawValue ?? (error as? Failure)?.rawValue ?? "unavailable"
            if sent || q["op"]=="receipt" {return ["state":"unknown","reason":"remote_check","step":step,"detail":detail]}
            return ["state":"refused","dispatched":"0","reason":"remote_preflight","step":step,"detail":detail]
        }
    }

    static func incoming(_ q:Packet)throws->Packet {
        guard let id=q["id"],UUID(uuidString:id)?.uuidString==id else {throw Failure.contents}
        if q==["op":"receipt","id":id] {return q}
        guard Set(q.keys)==["id","body","name","mode","position","app"],
              q["app"]=="TextEdit",q["mode"]=="direct",q["position"]=="empty",
              let name=q["name"],let body=q["body"],!body.isEmpty,body.utf8.count<=65536,!body.utf8.contains(0)
        else {throw Failure.contents}
        var target=q
        target.removeValue(forKey:"name")
        target["path"]=try Bridge.document(name)
        return target
    }
}

final class Receiver:NSObject,NSWindowDelegate {
    let session=UUID().uuidString
    let visual=VisualCheck()
    let gate=DispatchSemaphore(value:1)
    let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:440,height:118),
        styleMask:[.titled,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
    let label=NSTextField(labelWithString:"正在核对配对信息")
    var listener:NWListener?
    var timer:Timer?
    func windowWillClose(_ notification:Notification) {end()}
    @objc func end() {
        timer?.invalidate()
        listener?.cancel()
        NSApp.terminate(nil)
    }
    func start()throws {
        try check(Local.enabled && Local.unlocked() && AXIsProcessTrusted(),.permission)
        let pin=try AgentLink.peer()
        let l=try NWListener(using:AgentLink.parameters(try AgentLink.identity()),on:AgentLink.port)
        listener=l
        panel.isReleasedWhenClosed=false
        panel.delegate=self
        panel.title=(Bundle.main.object(forInfoDictionaryKey:"CFBundleName") as? String ?? "TypeDuo Agent")+" · 临时接收"
        panel.level = .floating
        panel.hidesOnDeactivate=false
        label.frame=NSRect(x:16,y:57,width:415,height:48)
        label.maximumNumberOfLines=2
        panel.contentView?.addSubview(label)
        let close=NSButton(title:"停止并退出",target:self,action:#selector(end))
        close.frame=NSRect(x:282,y:12,width:140,height:32)
        panel.contentView?.addSubview(close)
        panel.center()
        panel.orderFrontRegardless()
        l.stateUpdateHandler={ [weak self] state in
            switch state {
            case .ready:self?.label.stringValue="仅允许配对设备填写专用目录下已打开的空白 TXT 文稿。\n关闭窗口或锁屏后停止。"
            case .failed:self?.label.stringValue="监听失败，请检查网络和权限"
            default:break
            }
        }
        l.newConnectionHandler={ [weak self] c in
            guard let self,case .hostPort(let addr,_) = c.endpoint,
                  String(describing:addr).split(separator:"%").first.map(String.init)==pin["ip"],
                  self.gate.wait(timeout:.now()) == .success else {c.cancel();return}
            DispatchQueue.global(qos:.userInitiated).async {
                defer { self.gate.signal() }
                self.serve(Wire(c,pin))
            }
        }
        timer=Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { [weak self] _ in
            if !Local.enabled || !Local.unlocked() || (try? AgentLink.peer()) != pin {self?.end()}
        }
        l.start(queue:.main)
    }
    func serve(_ wire:Wire) {
        defer {visual.disconnect(wire);wire.close()}
        do {
            try wire.open()
            let challenge=try wire.receive(timeout:3)
            guard challenge["op"]=="visual.challenge",let id=challenge["task"],
                  Local.enabled,Local.unlocked() else {return}
            var answer=try visual.check(challenge,wire,session)
            answer["session"]=session
            try wire.send(answer)
            let confirm=try wire.receive(timeout:2)
            try check(confirm["session"]==session && confirm["op"]=="visual.confirm",.target)
            let ok=try visual.check(confirm,wire,session)
            let start=ProcessInfo.processInfo.systemUptime
            let rev=inputRevision()
            try wire.send(ok)
            let q=try Remote.incoming(wire.receive(timeout:2))
            try check(q["id"]==id && ProcessInfo.processInfo.systemUptime-start<2 &&
                      wire.authorized && Local.enabled && Local.unlocked(),.interrupted)
            let response=Local.run(q,remote:true) {wire.authorized && inputRevision()==rev}
            try wire.send(response)
        } catch {return}
    }
}
