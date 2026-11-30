//
//  Discovery.swift
//  PCMxMaxGod
//
//  Finds the PC on the LAN so the user never has to type an IP address.
//
//  The receiver broadcasts a UDP datagram once a second:
//
//      port 9910, to 255.255.255.255
//      "PCMXDISC1 <tcp_port> <hostname>"
//
//  A UDP listener on the phone picks the first one up and remembers the
//  sender's address. That address is where the video stream goes.
//
//  Bonjour/mDNS would be the conventional choice, but it needs a framework
//  (NWBrowser with _pcmxmaxgod._tcp) and a matching service registration on
//  the PC side that the Python stdlib cannot publish without a library. A
//  broadcast beacon works on every router that does not block broadcast, and
//  the app falls back to the manual address when it does.
//

import Foundation
import Network

struct DiscoveredHost {
    let host: String
    let port: Int
    let name: String
}

final class Discovery {

    static let shared = Discovery()

    private var listener: NWListener?
    private var queue = DispatchQueue(label: "com.pcmxmaxgod.discovery")
    private var onFound: ((DiscoveredHost) -> Void)?
    private var started = false

    /// Start listening for the beacon. Safe to call more than once.
    func start(onFound: @escaping (DiscoveredHost) -> Void) {
        self.onFound = onFound
        guard !started else { return }
        started = true

        // NWListener on a UDP port. `allowLocalEndpointReuse` matters here:
        // without it a second attempt fails with "address in use" because the
        // previous socket has not been released yet.
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = true

        guard let port = NWEndpoint.Port(rawValue: 9910) else { return }

        do {
            let listener = try NWListener(using: params, on: port)
            self.listener = listener

            listener.newConnectionHandler = { [weak self] connection in
                self?.receive(on: connection)
            }

            listener.stateUpdateHandler = { state in
                if case .failed = state {
                    self.started = false
                }
            }

            listener.start(queue: queue)
        } catch {
            started = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        started = false
    }

    private func receive(on connection: NWConnection) {
        connection.start(queue: queue)

        connection.receiveMessage { [weak self] data, _, _, _ in
            guard let self = self,
                  let data = data,
                  let text = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            // "PCMXDISC1 9911 DESKTOP-NAME"
            let parts = text.split(separator: " ", maxSplits: 2,
                                   omittingEmptySubsequences: true)
            guard parts.count >= 2,
                  parts[0] == "PCMXDISC1",
                  let port = Int(parts[1]),
                  let remote = connection.currentPath?.remoteEndpoint,
                  case let .hostPort(host, _) = remote else {
                connection.cancel()
                return
            }

            var hostText = ""
            switch host {
            case .ipv4(let addr):
                hostText = "\(addr)"
            case .ipv6(let addr):
                hostText = "\(addr)"
            case .name(let name, _):
                hostText = name
            @unknown default:
                hostText = ""
            }

            // Strip the IPv6 scope id that NWEndpoint prints as "%en0".
            if let percent = hostText.firstIndex(of: "%") {
                hostText = String(hostText[hostText.startIndex..<percent])
            }

            let name = parts.count > 2 ? String(parts[2]) : "PC"
            let found = DiscoveredHost(host: hostText, port: port, name: name)

            DispatchQueue.main.async {
                self.onFound?(found)
            }
            connection.cancel()
        }
    }
}
