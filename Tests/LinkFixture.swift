// Two fresh test identities and an ephemeral loopback port. No app or daily pins.
import Foundation
import Network
typealias Packet=[String:String]
enum Local {
    static let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
}
@main enum LinkFixture {
    static func main()throws {
        let role=CommandLine.arguments[2]
        let identity=try AgentLink.identity()
        if role=="identity" {print(identity.id);return}
        let pin=try AgentLink.peer()
        let tls=AgentLink.parameters(identity)
        // Test process only. The shipping app forbids loopback.
        tls.prohibitedInterfaceTypes=[.cellular,.other]
        tls.requiredInterfaceType = .loopback
        let endpoint=NWEndpoint.Host.ipv4(.loopback)
        if role=="listen" {
            tls.requiredLocalEndpoint = .hostPort(host:endpoint,port:.any)
            let listener=try NWListener(using:tls)
            listener.stateUpdateHandler={ state in
                switch state {
                case .ready:print(listener.port!.rawValue);fflush(stdout)
                case .failed:exit(4)
                default:break
                }
            }
            listener.newConnectionHandler={ c in
                let wire=Wire(c,pin)
                do {
                    try wire.open()
                    for i in 1...12 {
                        let msg=try wire.receive(timeout:4)
                        guard msg["i"]==String(i) else {throw LinkError.invalid}
                        try wire.send(["ack":String(i),"payload":msg["payload"]!])
                    }
                    try FileManager.default.removeItem(at:AgentLink.pin)
                    guard !wire.authorized else {throw LinkError.pin}
                    print("revoked");fflush(stdout)
                    usleep(200000)
                    exit(0)
                } catch {exit(5)}
            }
            listener.start(queue:DispatchQueue(label:"fixture.listen"))
            dispatchMain()
        }
        let c=NWConnection(host:endpoint,port:NWEndpoint.Port(rawValue:UInt16(CommandLine.arguments[3])!)!,using:tls)
        let wire=Wire(c,pin)
        defer {wire.close()}
        try wire.open()
        for i in 1...12 {
            let body=String(repeating:"範例🌏",count:i*600)
            try wire.send(["i":String(i),"payload":body])
            let reply=try wire.receive(timeout:4)
            guard reply==["ack":String(i),"payload":body] else {throw LinkError.invalid}
        }
        print("12 responses matched")
    }
}
