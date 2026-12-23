import Cocoa

typealias Packet = Message

// No peer, screen capture, app activation or source switching on this path.
enum Local {
#if CONNECT
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/"+Connect.storage,isDirectory:true)
#else
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/TypeDuoAgentBeta",isDirectory:true)
#endif
    static let paused=root.appendingPathComponent("paused")
    static let documents=root.appendingPathComponent("Documents",isDirectory:true)
    static var enabled:Bool { !FileManager.default.fileExists(atPath:paused.path) }
    static func setup()throws {
        for url in [root,documents] {
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let attrs=try FileManager.default.attributesOfItem(atPath:url.path)
            try check(url.resolvingSymlinksInPath().path==url.path && attrs[.ownerAccountID] as? UInt32==getuid() && (attrs[.posixPermissions] as? Int ?? 511)&0o077==0,.file)
        }
    }
    static func unlocked() -> Bool {
        guard let s=CGSessionCopyCurrentDictionary() as? [String:Any] else {return false}
        return s["kCGSSessionOnConsoleKey"] as? Bool == true &&
            s["CGSSessionScreenIsLocked"] as? Bool != true &&
            s["kCGSSessionUserIDKey"] as? UInt32 == getuid()
    }
    static func run(_ q:Message,remote:Bool=false, allowed:()->Bool = {true})->Message {
        let started=ProcessInfo.processInfo.systemUptime
        var out=["state":"refused","dispatched":"0"]
        do {
            guard let id=q["id"],UUID(uuidString:id)?.uuidString==id else {throw Failure.contents}
            out["id"]=id
            let journal=try WriteJournal(root:root.appendingPathComponent(remote ? "RemoteReceipts":"Receipts",isDirectory:true))
            if q.count==2,q["op"]=="receipt" {return try journal.receipt(id)}
            let lock=open(root.appendingPathComponent("lock").path,O_CREAT|O_WRONLY|O_NOFOLLOW|O_NONBLOCK,0o600)
            guard lock>=0 else {throw Failure.file}
            defer {close(lock)}
            try check(flock(lock,LOCK_EX|LOCK_NB)==0,.interrupted)
            let intent=Write.sha((Sharing.parallel ? "parallel:" : "")+q.keys.sorted().map{let s=q[$0]!;return $0+"="+String(s.utf8.count)+":"+s}.joined())
            if let old=try journal.prior(id) {
                try check(old["intent"]==intent,.interrupted)
                return try journal.receipt(id)
            }
            try journal.record(id,intent:intent,result:["state":"prepared"])
            try journal.record(id,intent:intent,result:["state":"committing"])
            // A protected directory can put a file metadata query on hold past
            // the MCP deadline. Never leave a worker that can commit later.
            let expiry=DispatchWorkItem { _exit(124) }
            DispatchQueue.global().asyncAfter(deadline:.now()+24,execute:expiry)
            defer {expiry.cancel()}
            do {
                try check(allowed() && enabled && unlocked(),.permission)
                if !remote && q["app"]=="Practice" {try Practice.create(q,&out)}
                else {
                    try check(AXIsProcessTrusted(),.permission)
                    try Directed.enter(q,&out,allowed:allowed)
                }
            }
            catch {
                out["state"]=out["dispatched"]=="1" ? "unknown":"refused"
                out["reason"]=String(describing:error)
            }
            out["nativeMs"]=String(Int((ProcessInfo.processInfo.systemUptime-started)*1000))
            do {try journal.record(id,intent:intent,result:out)}
            catch {return ["state":"unknown","id":id]}
        } catch {out["reason"]=String(describing:error)}
        return out
    }
}
