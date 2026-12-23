import Foundation
import Network

// Separate key store, port and protocol from personal relay. Only the paired LAN peer.
enum LinkError: Error { case unavailable, pin, invalid, timeout, revoked }
enum AgentLink {
    static let root = Local.root
    static func validIP(_ ip:String)->Bool {
        guard let addr=IPv4Address(ip) else {return false}
        let bytes=Array(addr.rawValue)
        return bytes[0]==10 || (bytes[0]==172 && (16...31).contains(bytes[1])) || (bytes[0]==192 && bytes[1]==168)
    }
    static let pin = root.appendingPathComponent("peer.json")
#if CONNECT
    static let port:NWEndpoint.Port = Connect.lab ? 54784 : 54783
    static let protocolName = Connect.lab ? "typeduo-lab/1" : "typeduo-connect/1"
#else
    static let port:NWEndpoint.Port = 54782
    static let protocolName = "typeduo-beta/1"
#endif
    static func identity() throws -> RelayIdentity {
        try RelayIdentity(directory:root.appendingPathComponent("identity"))
    }
    static func peer() throws -> Packet {
        let p = try JSONDecoder().decode(Packet.self,from:Data(contentsOf:pin))
        guard let host=p["ip"], validIP(host),let label=p["title"],!label.isEmpty,label.utf8.count<=160,
              p["fingerprint"]?.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil else { throw LinkError.pin }
        return p
    }
    static func parameters(_ identity:RelayIdentity) -> NWParameters {
        let p = NWParameters(tls:identity.tls())
        p.includePeerToPeer = false
        p.prohibitedInterfaceTypes = [.cellular,.other,.loopback]
        return p
    }
}
final class Wire {
    let connection:NWConnection
    let peer:Packet
    let token = UUID()
    let queue = DispatchQueue(label:"app.typeduo.agent.tls")
    init(_ connection:NWConnection,_ peer:Packet) { self.connection=connection; self.peer=peer }
    func close() { connection.cancel() }
    deinit { close() }
    private(set) var openFailure="network"
    func open() throws {
        let s = DispatchSemaphore(value:0)
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready,.failed,.cancelled,.waiting:s.signal()
            default:break
            }
        }
        connection.start(queue:queue)
        guard s.wait(timeout:.now()+3) == .success else {
            openFailure="timeout";close();throw LinkError.timeout
        }
        guard authorized else {
            switch connection.state {
            case .ready, .failed(.tls(_)), .waiting(.tls(_)):openFailure="identity"
            case .failed(.posix(.ECONNREFUSED)), .waiting(.posix(.ECONNREFUSED)):openFailure="closed"
            default:break
            }
            close()
            throw LinkError.unavailable
        }
    }
    var authorized:Bool {
        guard let id=RelayIdentity.peerID(connection), id == peer["fingerprint"],
              (try? AgentLink.peer()) == peer else {return false}
        return true
    }
    func send(_ obj:Packet) throws {
        var p=obj; p["protocol"]=AgentLink.protocolName
        let data=try JSONEncoder().encode(p)
        guard data.count <= 410000,authorized else {throw LinkError.invalid}
        var count=UInt32(data.count).bigEndian
        let frame=withUnsafeBytes(of:&count){Data($0)}+data
        let s=DispatchSemaphore(value:0)
        var ok=false
        connection.send(content:frame,completion:.contentProcessed {err in ok=err == nil;s.signal()})
        guard s.wait(timeout:.now()+5) == .success,ok else {throw LinkError.timeout}
    }
    private func read(_ n:Int,_ timeout:Int) throws -> Data {
        let s=DispatchSemaphore(value:0)
        var data:Data?
        connection.receive(minimumIncompleteLength:n,maximumLength:n) {d,_,_,_ in data=d;s.signal()}
        guard s.wait(timeout:.now()+Double(timeout)) == .success, let d=data,d.count == n else {throw LinkError.timeout}
        return d
    }
    func receive(timeout:Int=18) throws -> Packet {
        let n=try read(4,timeout).reduce(0){$0*256+Int($1)}
        guard (1...410000).contains(n) else {throw LinkError.invalid}
        var obj=try JSONDecoder().decode(Packet.self,from:read(n,5))
        guard obj.removeValue(forKey:"protocol") == AgentLink.protocolName,authorized else {throw LinkError.pin}
        return obj
    }
}
