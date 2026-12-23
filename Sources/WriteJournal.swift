import Foundation

// Each request has a permanent tombstone. Never convert an interrupted commit
// into a new request. A terminal receipt is immutable across process restarts.
struct WriteJournal {
    let root: URL
    init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,
                                                attributes:[.posixPermissions:0o700])
        guard root.resolvingSymlinksInPath().path == root.path else { throw Failure.file }
    }
    private func file(_ id: String) throws -> URL {
        guard UUID(uuidString:id)?.uuidString == id else { throw Failure.file }
        let url = root.appendingPathComponent(id)
        guard url.resolvingSymlinksInPath() == url else { throw Failure.file }
        return url
    }
    func prior(_ id:String) throws -> Packet? {
        let url = try file(id)
        guard FileManager.default.fileExists(atPath:url.path) else { return nil }
        let p = try JSONDecoder().decode(Packet.self,from:Data(contentsOf:url))
        guard p["id"] == id, p["intent"] != nil else { throw Failure.file }
        return p
    }
    func receipt(_ id:String) throws -> Packet {
        guard var p = try prior(id) else { return ["state":"unknown","id":id] }
        p.removeValue(forKey:"intent")
        if p["state"] == "committing" || p["state"] == "prepared" { p["state"]="unknown" }
        return p
    }
    func record(_ id:String, intent:String, result:Packet) throws {
        let url = try file(id)
        var p = result
        p["id"]=id
        p["intent"]=intent
        let first = p["state"]=="prepared"
        if !first {
            guard let old=try prior(id), old["intent"]==intent,
                  (old["state"]=="prepared" && ["committing","refused"].contains(p["state"] ?? "")) ||
                  (old["state"]=="committing" && ["verified","refused","unknown","mismatch"].contains(p["state"] ?? ""))
            else { throw Failure.interrupted }
        }
        try JSONEncoder().encode(p).write(to:url,options:first ? .withoutOverwriting : .atomic)
        let handle = try FileHandle(forWritingTo:url)
        defer { try? handle.close() }
        try handle.synchronize()
    }
}
