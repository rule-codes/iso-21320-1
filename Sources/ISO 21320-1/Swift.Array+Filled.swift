import Byte
import _Concurrency

extension Array where Element == Byte {

    package static func filled<Value, Failure: Swift::Error>(
        capacity: Int,
        _ body: (inout OutputSpan<Byte>) async throws(Failure) -> Value
    ) async throws(Failure) -> (bytes: [Byte], value: Value) {
        let scratch = UnsafeMutableBufferPointer<Byte>.allocate(capacity: capacity)
        defer { unsafe scratch.deallocate() }
        var output = unsafe OutputSpan(buffer: scratch, initializedCount: 0)
        let value = try await body(&output)
        let isSame = unsafe output.withUnsafeMutableBufferPointer { buffer, _ in
            unsafe buffer.baseAddress == scratch.baseAddress && buffer.count == scratch.count
        }
        guard isSame else { return ([], value) }
        return (unsafe Array(UnsafeBufferPointer(rebasing: scratch.prefix(output.finalize(for: scratch)))), value)
    }
}
