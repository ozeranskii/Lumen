/// Runs an operation, cancelling it and throwing an error if it doesn't finish in time.
///
/// The operation and a timer run as child tasks of a task group, so neither outlives the
/// call: whichever finishes first cancels the other. The operation must respond to
/// cancellation for the call to return promptly after the deadline.
///
/// - Parameters:
///   - duration: How long the operation may run.
///   - timeoutError: The error to throw when the deadline passes first.
///   - operation: The work to run.
/// - Returns: The operation's result.
/// - Throws: `timeoutError()` after the deadline, the operation's own error, or
///   `CancellationError` if the calling task is cancelled.
func withTimeout<Success: Sendable>(
    _ duration: Duration,
    throwing timeoutError: @autoclosure () -> any Error,
    operation: @escaping @Sendable @isolated(any) () async throws -> Success
) async throws -> Success {
    try await withThrowingTaskGroup(of: Success?.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: duration)
            return nil
        }
        defer { group.cancelAll() }
        guard case let result?? = try await group.next() else { throw timeoutError() }
        return result
    }
}

/// Starts every operation at once and waits until they all finish or the time is up,
/// whichever comes first.
///
/// Unlike ``withTimeout(_:throwing:operation:)``, it doesn't need the operations to respond
/// to cancellation: the ones still running at the deadline go on in unstructured tasks, and
/// nobody waits for them. Use it for work that may be dropped, such as asking nodes to
/// leave a fabric that's about to be erased anyway.
///
/// - Parameters:
///   - operations: The work to run.
///   - limit: How long to wait for all of it.
/// - Returns: The number of operations that finished in time.
@discardableResult
func runAll(
    _ operations: [@Sendable @isolated(any) () async -> Void],
    waitingAtMost limit: Duration
) async -> Int {
    guard !operations.isEmpty else { return 0 }
    let (finished, continuation) = AsyncStream.makeStream(of: Void.self)
    for operation in operations {
        Task {
            await operation()
            continuation.yield()
        }
    }
    let deadline = Task {
        try? await Task.sleep(for: limit)
        continuation.finish()
    }
    defer { deadline.cancel() }
    var count = 0
    for await _ in finished {
        count += 1
        if count == operations.count { break }
    }
    return count
}
