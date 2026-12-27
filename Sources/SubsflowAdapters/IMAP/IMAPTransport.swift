import Foundation
import Network

/// The bytes under an IMAP conversation. Tests replace it with a made-up server.
protocol IMAPTransport: Sendable {
    func open() async throws
    func send(_ data: Data) async throws
    /// At least one byte. Throws once the connection is closed.
    func receive() async throws -> Data
    func close()
}

enum IMAPTransportError: Error {
    case closed
    case timedOut
    case failed(String)
}

/// TLS to Gmail. The system checks the server's certificate and host name.
final class TLSTransport: IMAPTransport {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "subsflow.imap")
    private let timeout: TimeInterval

    init(host: String = "imap.gmail.com", port: UInt16 = 993, timeout: TimeInterval = 60) {
        connection = NWConnection(host: .init(host), port: .init(rawValue: port)!, using: .tls)
        self.timeout = timeout
    }

    func open() async throws {
        try await perform { finish in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(.success(()))
                // Waiting means there is no usable network or the server can't be reached at the moment.
                case .waiting(let error), .failed(let error):
                    finish(.failure(IMAPTransportError.failed(error.localizedDescription)))
                case .cancelled: finish(.failure(IMAPTransportError.closed))
                default: break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ data: Data) async throws {
        try await perform { finish in
            connection.send(
                content: data,
                completion: .contentProcessed { error in
                    finish(error.map { .failure(IMAPTransportError.failed($0.localizedDescription)) } ?? .success(()))
                })
        }
    }

    func receive() async throws -> Data {
        try await perform { finish in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, _, error in
                if let data, !data.isEmpty {
                    finish(.success(data))
                } else if let error {
                    finish(.failure(IMAPTransportError.failed(error.localizedDescription)))
                } else {
                    finish(.failure(IMAPTransportError.closed))
                }
            }
        }
    }

    func close() { connection.cancel() }

    /// Runs one callback-based step, giving up on it (and on the connection) after the timeout or when the
    /// task is cancelled.
    private func perform<Value: Sendable>(
        _ start: (@escaping @Sendable (Result<Value, any Error>) -> Void) -> Void
    ) async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let once = Once(continuation)
                let deadline = DispatchWorkItem { [connection] in
                    once.resume(.failure(IMAPTransportError.timedOut))
                    connection.cancel()
                }
                queue.asyncAfter(deadline: .now() + timeout, execute: deadline)
                nonisolated(unsafe) let pendingDeadline = deadline
                start { result in
                    pendingDeadline.cancel()
                    once.resume(result)
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }
}

/// A continuation that ignores everything after its first result.
private final class Once<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, any Error>?

    init(_ continuation: CheckedContinuation<Value, any Error>) { self.continuation = continuation }

    func resume(_ result: Result<Value, any Error>) {
        let waiting = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
    }
}
