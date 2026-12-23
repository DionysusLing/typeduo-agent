import Cocoa
import ScreenCaptureKit
import Vision
import CryptoKit

typealias Message = [String:String]

final class Peer {
    let session:String
    init(_ id:String) { session=id }
    private func matches(_ token:String,_ id:String,_ digest:String) -> Bool {
        guard token.hasPrefix("TD3-"), token.count == 40,
              UUID(uuidString:String(token.dropFirst(4))) != nil else { return false }
        return SHA256.hash(data:Data((session+"|"+id+"|"+token).utf8)).map { String(format:"%02x",$0) }.joined() == digest
    }

    func read(_ target:Sharing, _ id:String, _ digest:String, _ deadline:TimeInterval, freeze:Bool = false) async throws -> (String,Int) {
        let window = target.window
        let cfg = SCStreamConfiguration()
        cfg.width = Int(window.frame.width)
        cfg.height = Int(window.frame.height)
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        cfg.capturesAudio = false
        let filter = SCContentFilter(desktopIndependentWindow:window)
        var frames = 0
        var frozen: CGImage?
        while now < deadline {
            let image: CGImage
            if let frozen { image = frozen }
            else {
                image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg)
                if freeze { frozen = image }
            }
            frames += 1
            let qr = VNDetectBarcodesRequest()
            qr.symbologies = [.qr]
            qr.regionOfInterest = CGRect(x:0.2,y:0.12,width:0.6,height:0.76)
            try VNImageRequestHandler(cgImage:image).perform([qr])
            let hits = (qr.results ?? []).compactMap { $0.payloadStringValue }.filter { $0.hasPrefix("TD3-") }
            guard hits.count <= 1 else { throw Stop.unexpected }
            if let token = hits.first, matches(token,id,digest) { return (token,frames) }
            try await Task.sleep(nanoseconds:20_000_000)
        }
        throw Stop.timeout
    }
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
 }
