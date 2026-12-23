import Cocoa

final class Welcome:NSObject,NSWindowDelegate {
    let window=NSWindow(contentRect:NSMakeRect(0,0,524,502),styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
    let primary=NSButton(), detail=NSTextField(wrappingLabelWithString:"")
    var options=[Client:NSButton]()
    var sample:URL?
    var working=false
    let disconnect=NSButton(), showSample=NSButton(), tryAI=NSButton()
    var available=[Client]()
    let testName="Kyoto-"+String(UUID().uuidString.prefix(8))+".rtf"
    static func show(){
        let ui=Welcome()
        ui.build()
        withExtendedLifetime(ui){NSApp.run()}
    }
    func windowShouldClose(_ sender:NSWindow)->Bool { !working }
    func windowWillClose(_ notification:Notification){ NSApp.terminate(nil) }
    func build(){
        window.isReleasedWhenClosed=false
        window.delegate=self
        window.title=Connect.name
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent=true
        let parent=window.contentView!
        func place(_ v:NSView,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {
            v.frame=NSMakeRect(x,y,w,h)
            parent.addSubview(v)
        }
        func title(_ text:String,_ size:CGFloat,_ y:CGFloat,_ secondary:Bool=false){
            let v=NSTextField(labelWithString:text)
            v.font = .systemFont(ofSize:size,weight:secondary ? .medium:.bold)
            v.textColor=secondary ? .secondaryLabelColor:.labelColor
            place(v,112,y,400,30)
        }
        let icon=NSImageView()
        icon.image=NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        place(icon,24,396,76,76)
        title("TypeDuo Agent",25,432)
        title((Connect.lab ? "独立验收版   /   ":"Mac   /   ")+Connect.version,13,397,true)
        let ready=Connect.installed
        let subtitle=NSTextField(wrappingLabelWithString:ready ?
            (Connect.lab ? "选择要验收的客户端。只连接隔离配置，保留日常设置。" : "选择要连接的客户端。将为当前用户安装本地插件和技能。") :
            "让 AI 在指定文稿和网页填写文字，核对输入结果。\n安装到你的「应用程序」，不更换输入法。")
        subtitle.font = .systemFont(ofSize:15)
        place(subtitle,34,326,461,55)
        if ready {
            for (index,client) in Client.allCases.enumerated() {
                let b=NSButton(checkboxWithTitle:client.rawValue,target:self,action:#selector(selectionChanged))
                b.font = .systemFont(ofSize:15,weight:.medium)
                b.isEnabled=false
                options[client]=b
                place(b,35,298-CGFloat(index*36),450,28)
            }
            DispatchQueue.global().async {
                let found=Client.allCases.filter{$0.binary != nil}
                DispatchQueue.main.async {
                    for (c,b) in self.options {
                        b.isEnabled=found.contains(c)
                        if !b.isEnabled { b.title+="    ·    未找到兼容版本" }
                        else if Connect.lab {b.state = .on}
                        else if c.custom != nil {b.title+="    ·    自定义配置"}
                    }
                    self.available=found
                    self.selectionChanged()
                    self.primary.isEnabled=true
                }
            }
        } else {
            let info=NSTextField(wrappingLabelWithString:"01    试写「京都 · Hello · Café」，核对文字和格式。\n\n02    选择 Codex 或 Claude Code，连接后新建对话。")
            info.font = .systemFont(ofSize:14,weight:.medium)
            place(info,34,241,447,77)
        }
        detail.font = .systemFont(ofSize:13)
        detail.textColor = .secondaryLabelColor
        detail.stringValue=ready ? "验证将新建一份私有练习稿，无需系统权限。\n编辑外部应用时，才需要开启辅助功能。" : "不使用剪贴板，不会自动发送。\n连接客户端前，会请你选择。"
        place(detail,34,99,461,148)
        primary.title=ready ? "验证练习稿":(Connect.fm.fileExists(atPath:Connect.target.path) ? "更新并打开":"安装并打开")
        primary.bezelStyle = .rounded
        primary.controlSize = .large
        primary.isEnabled = !ready
        primary.target=self; primary.action=#selector(start)
        primary.keyEquivalent="\r"
        place(primary,318,22,177,42)
        if ready {
            let pause=NSButton(title:Local.enabled ? "暂停输入":"恢复输入",target:self,action:#selector(toggle))
            place(pause,27,26,102,32)
            let ax=NSButton(title:AXIsProcessTrusted() ? "辅助功能已开":"辅助功能…",target:self,action:#selector(permission))
            ax.isEnabled = !AXIsProcessTrusted()
            place(ax,136,26,123,32)
        }
        if ready {
            for (button,label,action,x,w) in [
                (disconnect,"断开所选",#selector(removeClients),27,114),
                (showSample,"显示练习稿",#selector(reveal),145,121),
                (tryAI,"让 AI 试试看",#selector(challenge),315,181)] {
                button.title=label;button.bezelStyle = .rounded
                button.target=self;button.action=action;button.isEnabled=false
                place(button,CGFloat(x),68,CGFloat(w),30)
            }
        }
        window.center();window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    @objc func selectionChanged(){
        disconnect.isEnabled = !working && options.values.contains(where:{$0.state == .on})
        primary.title=options.values.contains(where:{$0.state == .on}) ? "连接并验证":"验证练习稿"
    }
    @objc func permission(){
        _=AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
    }
    @objc func toggle(_ button:NSButton){
        do {
            if Local.enabled {try Data().write(to:Local.paused,options:.atomic)}
            else {try Connect.fm.removeItem(at:Local.paused)}
            button.title=Local.enabled ? "暂停输入":"恢复输入"
        } catch {detail.stringValue="未能更改输入状态"}
    }
    @objc func reveal(){
        if let sample {NSWorkspace.shared.activateFileViewerSelecting([sample])}
    }
    @objc func challenge(){
        guard let sample else {return}
        let msg=NSAlert()
        msg.messageText="请把下面的任务交给新对话"
        let prompt="在本机私人练习区新建 "+testName+"，正文为「京都 · Hello · Café」（不含引号），只把 Hello 加粗、Café 设为斜体。请核对结果，不发送。"
        msg.informativeText="选中并复制任务。完成后回来核对文件，无需授予辅助功能。"
        let field=NSTextField(wrappingLabelWithString:prompt)
        field.frame=NSMakeRect(0,0,355,78);field.isSelectable=true
        msg.accessoryView=field
        msg.addButton(withTitle:"核对文件")
        msg.addButton(withTitle:"关闭")
        guard msg.runModal() == .alertFirstButtonReturn else {return}
        let other=Practice.folder.appendingPathComponent(testName)
        let check=NSAlert()
        check.messageText="没有找到完全一致的练习稿"
        check.informativeText="检查对话与原始回执。结果不明时不要重复写入。"
        if let a=try? safeSample(sample),let b=try? safeSample(other),a==b {
            check.messageText="文字、粗体和斜体均一致"
            check.informativeText=testName+" 与自检样稿逐字节相同。此处只核对文件，调用来源请看对话。"
        }
        check.runModal()
    }
    private func safeSample(_ file:URL)throws->Data {
        let attrs=try Connect.fm.attributesOfItem(atPath:file.path)
        guard file.resolvingSymlinksInPath().path==file.path,attrs[.type] as? FileAttributeType == .typeRegular,
              attrs[.ownerAccountID] as? UInt32==getuid(),attrs[.referenceCount] as? Int==1,
              (attrs[.size] as? Int ?? 4097) <= 4096 else {throw SetupError.receipt}
        return try Data(contentsOf:file)
    }
    @objc func removeClients(){
        let a=NSAlert()
        a.messageText="断开所选客户端？"
        a.informativeText=Client.allCases.filter{options[$0]?.state == .on}.map{$0.rawValue}.joined(separator:"、")+" 将移除本插件，保留本地市场、练习稿与系统授权。已有对话请重启。"
        a.addButton(withTitle:"取消");a.addButton(withTitle:"断开")
        if a.runModal() == .alertSecondButtonReturn {operate(remove:true)}
    }
    @objc func start(){operate(remove:false)}
    func operate(remove:Bool){
        guard !working else {return}
        if !Connect.installed {
            do {
                try Connect.install()
                let config=NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance=true
                NSWorkspace.shared.openApplication(at:Connect.target,configuration:config){ app,_ in
                    DispatchQueue.main.async {
                        if app?.bundleIdentifier==Bundle.main.bundleIdentifier {NSApp.terminate(nil)}
                        else {self.detail.stringValue="请从「应用程序」打开 "+Connect.name}
                    }
                }
            } catch {detail.stringValue=(error as? SetupError)?.rawValue ?? "安装失败，原应用已保留"}
            return
        }
        guard remove || Local.enabled else {detail.stringValue="输入已暂停";return}
        let clients=Client.allCases.filter{options[$0]?.state == .on}
        working=true;primary.isEnabled=false;disconnect.isEnabled=false;tryAI.isEnabled=false;showSample.isEnabled=false
        for b in options.values {b.isEnabled=false}
        detail.stringValue="正在检查签名、插件和练习稿…"
        DispatchQueue.global().async {
            var report=[String]()
            var file:URL?
            do {
                if !clients.isEmpty { try Connect.setupMarket() }
                for client in clients {
                    do {try client.connect(remove:remove);report.append(client.rawValue+(remove ? "    ✓  插件已断开":"    ✓  插件已启用"))}
                    catch {report.append(client.rawValue+"    "+((error as? SetupError)?.rawValue ?? "无法核对插件"))}
                }
                if !remove {
                file=Practice.folder.appendingPathComponent(try Connect.sample())
                report.append("✓  本机 3 项工具可用，练习稿文字与格式已核对")
                if !clients.isEmpty {report.append("插件启用后，请新建对话试用。练习稿仅验证本机。")}
                }
            } catch {report.append((error as? SetupError)?.rawValue ?? "无法完成检查")}
            let message=report.joined(separator:"\n"),result=file
            DispatchQueue.main.async {
                self.detail.stringValue=message
                self.detail.textColor = .labelColor
                self.sample=result
                self.working=false
                self.showSample.isEnabled=result != nil
                self.tryAI.isEnabled=result != nil
                for (client,button) in self.options {
                    button.state = .off
                    button.isEnabled=self.available.contains(client)
                }
                self.selectionChanged()
                self.primary.isEnabled=true
            }
        }
    }
}
