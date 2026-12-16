import Foundation
import CryptoKit
import Network

// Same-device transport for the widget. No LAN interface or discovery.
// Each build gets a new random key. Only widget display data travels here.
enum LocalSync {
    static let endpoint = NWEndpoint.hostPort(host:"127.0.0.1",port:49639)
    static let key = SymmetricKey(data:Data(buildBytes))
    static let queue = DispatchQueue(label:"WakeUp.widget.local")
    static let limit = 2_000_000
    static func listen(payload:@escaping () -> Data?, ready:@escaping (Bool)->Void,
                       sent:@escaping (Data)->Void) throws -> NWListener {
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = endpoint
        options.allowLocalEndpointReuse = true
        let server = try NWListener(using:options)
        server.stateUpdateHandler = { state in
            switch state {
            case .ready: ready(true)
            case .failed(_): ready(false)
            default: break
            }
        }
        server.newConnectionHandler = { client in
            client.start(queue:queue)
            queue.asyncAfter(deadline:.now()+3) { client.cancel() }
            client.receive(minimumIncompleteLength:48,maximumLength:48) { request,_,_,_ in
                guard let request, request.count == 48,
                      HMAC<SHA256>.isValidAuthenticationCode(request.suffix(32), authenticating:request.prefix(16),using:key),
                      let data = payload(), data.count < limit,
                      let box = try? AES.GCM.seal(data,using:key,authenticating:request).combined else {
                    client.cancel(); return
                }
                var count = UInt32(box.count).bigEndian
                let packet = withUnsafeBytes(of:&count) { Data($0) } + box
                client.send(content:packet,completion:.contentProcessed { error in
                    guard error == nil else { client.cancel(); return }
                    client.receive(minimumIncompleteLength:32,maximumLength:32) { ack,_,_,_ in
                        if let ack, HMAC<SHA256>.isValidAuthenticationCode(ack,authenticating:box,using:key) { sent(data) }
                        client.cancel()
                    }
                })
            }
        }
        server.start(queue:queue)
        return server
    }
    static func receive(_ completion:@escaping (Data?)->Void) {
        queue.async {
            let client = NWConnection(to:endpoint,using:.tcp)
            let nonce = withUnsafeBytes(of:UUID().uuid) { Data($0) }
            let request = nonce + Data(HMAC<SHA256>.authenticationCode(for:nonce,using:key))
            var done = false
            func finish(_ bytes:Data?) {
                guard !done else { return }
                done = true
                client.cancel()
                completion(bytes)
            }
            queue.asyncAfter(deadline:.now()+2) { finish(nil) }
            client.start(queue:queue)
            client.send(content:request,completion:.contentProcessed { error in
                guard error == nil else { finish(nil); return }
                client.receive(minimumIncompleteLength:4,maximumLength:4) { header,_,_,_ in
                    guard let header,header.count == 4 else { finish(nil); return }
                    let n = header.reduce(0) { $0 * 256 + Int($1) }
                    guard (28...limit+28).contains(n) else { finish(nil); return }
                    client.receive(minimumIncompleteLength:n,maximumLength:n) { box,_,_,_ in
                        guard !done, let box, box.count == n,
                              let sealed = try? AES.GCM.SealedBox(combined:box),
                              let bytes = try? AES.GCM.open(sealed,using:key,authenticating:request) else {
                            finish(nil); return
                        }
                        let ack = Data(HMAC<SHA256>.authenticationCode(for:box,using:key))
                        client.send(content:ack,completion:.contentProcessed { _ in finish(bytes) })
                    }
                }
            })
        }
    }
}
