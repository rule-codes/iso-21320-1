import Byte
import Cardinal
import Standard_Library_Extensions_Test_Support
import Stream
import Testing

@testable import ISO_21320_1

@Suite(.hang)
struct `ISO.21320.1.Archive Claims Tests` {
    typealias Archive = ISO.`21320`.`1`.Archive

    private static func record(claiming size: Int) -> Archive.Record {
        Archive.Record(
            made: 0x031E,
            flags: Archive.Record.deferred,
            method: 0,
            time: 0,
            date: 0x0021,
            checksum: 0,
            compressed: size,
            size: size,
            offset: 0,
            hints: 0,
            attributes: 0,
            name: [Byte(bitPattern: 0x61)],
            comment: [],
            modified: nil,
            fields: []
        )
    }

    private static func source(claiming size: Int) async throws -> Archive.Source<Fault> {
        var local: [UInt8] = []
        var header = record(claiming: 0)
        header.flags = 0
        header.writeLocal(fields: [], to: &local)
        local[6] = 8
        var tail: [UInt8] = []
        record(claiming: size).writeCentral(to: &tail)
        let start = Int.max - tail.count - 98
        Archive.End(count: 1, size: tail.count, offset: start).write(comment: [], to: &tail)
        let (first, last) = (local, tail)

        return try await Archive.Source(count: Cardinal(UInt(Int.max))) { position, output throws(Fault) in
            guard position < first.count || position >= start else { return output.append(repeating: Byte(bitPattern: 0), count: output.freeCapacity) }
            let bytes = position < first.count ? first[position...] : last.dropFirst(position - start)
            for byte in bytes.prefix(output.freeCapacity) { output.append(Byte(bitPattern: byte)) }
        }
    }

    @Test
    func `an entry that claims all a source can hold is copied until the destination refuses`() async throws {
        let source = try await Self.source(claiming: Int.max - 31)
        let entry = try #require(source.entries.first)
        var writer = Archive.Writer(Appended(trace: Trace(), allowed: 1))

        #expect(entry.size == Int.max - 31)
        await #expect(throws: Archive.Failure<Fault, Fault>.destination(.refused)) { try await writer.copy(entry, from: source) }
    }

    @Test
    func `a source that replaces the memory it was given has given nothing`() async throws {
        await #expect(throws: Archive.Failure<Fault, Never>.directory(.truncated)) {
            _ = try await Archive.Source(count: 100) { _, output throws(Fault) in output = OutputSpan() }
        }
    }
}
