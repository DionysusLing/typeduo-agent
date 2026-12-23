import Cocoa
import CoreImage

// Single-use challenge shared by visual tests and the isolated C2 fixture.
// Protocol state is confined to Remote.work. Only the panel lives on main.
final class VisualCheck {
    private weak var owner: Wire?
    private var task = "", token = ""
    private var expires: TimeInterval = 0
    private var panel: NSPanel?
    private var picture: NSImageView?
    private var displayed = ""
    private let context = CIContext()
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func disconnect(_ w: Wire) {
        guard owner === w else { return }
        invalidate()
    }
    private func invalidate() {
        let prior=token
        DispatchQueue.main.async { [weak self] in
            guard let self,!prior.isEmpty,self.displayed==prior else {return}
            self.panel?.orderOut(nil)
            self.picture?.image=nil
            self.displayed=""
        }
        owner = nil
        token = ""
        expires = 0
    }

    func check(_ q: Packet, _ w: Wire, _ session: String) throws -> Packet {
        guard let id = q["task"], UUID(uuidString:id)?.uuidString == id else { throw LinkError.invalid }
        if q["op"] == "visual.challenge" {
            guard owner == nil || now >= expires else { throw LinkError.invalid }
            invalidate()
            let code = "TD3-" + UUID().uuidString
            guard let qr = CIFilter(name:"CIQRCodeGenerator", parameters:[
                "inputMessage":Data(code.utf8), "inputCorrectionLevel":"M"])?.outputImage else { throw LinkError.invalid }
            let scaled = qr.transformed(by:CGAffineTransform(scaleX:10,y:10))
            guard let image = context.createCGImage(scaled,from:scaled.extent) else { throw LinkError.invalid }
            mainSync { self.display(image, code) }
            owner = w
            task = id
            token = code
            expires = now + 2
            return ["state":"challenge","digest":sha(session+"|"+id+"|"+code)]
        }
        guard q["op"] == "visual.confirm", owner === w else { throw LinkError.invalid }
        defer { invalidate() }
        guard now < expires, task == id, q["token"] == token else { throw LinkError.invalid }
        return ["state":"visualMatch","task":id,"session":session]
    }

    private func display(_ image: CGImage, _ code: String) {
        if panel == nil {
            let p = NSPanel(contentRect:NSRect(x:0,y:0,width:380,height:380),
                            styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            p.backgroundColor = .white
            p.isReleasedWhenClosed = false
            p.level = .floating
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            let v = NSImageView(frame:p.contentView!.bounds)
            v.imageScaling = .scaleNone
            p.contentView!.addSubview(v)
            if let frame = NSScreen.main?.visibleFrame {
                p.setFrameOrigin(NSPoint(x:floor(frame.midX-190),y:floor(frame.midY-190)))
            }
            panel = p
            picture = v
        }
        displayed = code
        picture?.image = NSImage(cgImage:image,size:NSSize(width:image.width,height:image.height))
        panel?.orderFrontRegardless()
        panel?.displayIfNeeded()
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
            guard let self, self.displayed == code else { return }
            self.panel?.orderOut(nil)
            self.picture?.image = nil
            self.displayed = ""
        }
    }
}
