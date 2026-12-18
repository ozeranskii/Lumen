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
