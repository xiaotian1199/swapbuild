import Foundation
import Network

final class DiagServer {
    private let queue = DispatchQueue(label: "heal.diag")
    private var listener: NWListener?

    func start() {
        do {
            let l = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: 2081)!)
            l.stateUpdateHandler = { st in
                DiagLog.shared.log("diag listener state=\(st)")
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.handle(conn)
            }
            l.start(queue: queue)
            listener = l
            DiagLog.shared.log("diag server listen 2081")
        } catch {
            DiagLog.shared.log("diag server error \(error)")
        }
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        let text = DiagLog.shared.dump()
        conn.send(content: Data(text.utf8), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}
