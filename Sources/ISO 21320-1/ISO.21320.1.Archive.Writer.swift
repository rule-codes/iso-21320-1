public import Byte
import CRC
import IETF_RFC_1951
public import Stream
internal import _Concurrency

extension ISO.`21320`.`1`.Archive {

    public struct Writer<Destination: Stream.Writer & ~Copyable>: ~Copyable where Destination.End == Void {

        var destination: Destination

        var layout = ISO.`21320`.`1`.Archive.Layout()

        var isBroken = false

        public init(_ destination: consuming Destination) {
            self.destination = destination
        }
    }
}

extension ISO.`21320`.`1`.Archive.Writer: Sendable where Destination: Sendable & ~Copyable {}

extension ISO.`21320`.`1`.Archive.Writer where Destination: ~Copyable {

    static var piece: Int { 65_536 }

    public mutating func add(
        path: ISO.`21320`.`1`.Name,
        data: [UInt8],
        compression: ISO.`21320`.`1`.Compression.Setting = .enabled,
        metadata: ISO.`21320`.`1`.Metadata? = nil
    ) async throws(ISO.`21320`.`1`.Archive.Failure<Never, Destination.Failure>) {
        do throws(ISO.`21320`.`1`.Archive.Interruption<Never, Destination.Failure>) {
            try await append(path: path, data: data, compression: compression, metadata: metadata)
        } catch {
            throw ISO.`21320`.`1`.Archive.Failure(error)
        }
    }

    package mutating func append(
        path: ISO.`21320`.`1`.Name,
        data: [UInt8],
        compression: ISO.`21320`.`1`.Compression.Setting,
        metadata: ISO.`21320`.`1`.Metadata?
    ) async throws(ISO.`21320`.`1`.Archive.Interruption<Never, Destination.Failure>) {
        let entry: ISO.`21320`.`1`.Archive.Entry
        do throws(ISO.`21320`.`1`.Archive.Error) {
            try check()
            entry = try ISO.`21320`.`1`.Archive.Entry(path: path, data: data, compression: compression, metadata: metadata)
        } catch {
            throw .archive(error)
        }
        do throws(Destination.Failure) {
            try await place(entry.record, fields: entry.fields)
            try await write(entry.data)
        } catch {
            throw .destination(error)
        }
        isBroken = false
    }

    public mutating func add(
        path: ISO.`21320`.`1`.Name,
        payload: ISO.`21320`.`1`.Archive.Payload,
        metadata: ISO.`21320`.`1`.Metadata? = nil
    ) async throws(ISO.`21320`.`1`.Archive.Failure<Never, Destination.Failure>) {
        let record: ISO.`21320`.`1`.Archive.Record
        do throws(ISO.`21320`.`1`.Archive.Error) {
            try check()
            let stated = try ISO.`21320`.`1`.Archive.Record(path: path, metadata: metadata)
            record = ISO.`21320`.`1`.Archive.Record(stated, holding: payload)
        } catch {
            throw .archive(error)
        }
        do throws(Destination.Failure) {
            try await place(record, fields: record.stated)
            try await write(payload.bytes)
        } catch {
            throw .destination(error)
        }
        isBroken = false
    }

    public mutating func add<Reader: Stream.Reader & ~Copyable>(
        path: ISO.`21320`.`1`.Name,
        from reader: inout Reader,
        compression: ISO.`21320`.`1`.Compression.Setting = .enabled,
        metadata: ISO.`21320`.`1`.Metadata? = nil
    ) async throws(ISO.`21320`.`1`.Archive.Failure<Reader.Failure, Destination.Failure>) {
        do throws(ISO.`21320`.`1`.Archive.Interruption<Reader.Failure, Destination.Failure>) {
            try await append(path: path, from: &reader, compression: compression, metadata: metadata)
        } catch {
            throw ISO.`21320`.`1`.Archive.Failure(error)
        }
    }

    package mutating func append<Reader: Stream.Reader & ~Copyable>(
        path: ISO.`21320`.`1`.Name,
        from reader: inout Reader,
        compression: ISO.`21320`.`1`.Compression.Setting,
        metadata: ISO.`21320`.`1`.Metadata?
    ) async throws(ISO.`21320`.`1`.Archive.Interruption<Reader.Failure, Destination.Failure>) {
        var record: ISO.`21320`.`1`.Archive.Record
        do throws(ISO.`21320`.`1`.Archive.Error) {
            try check()
            record = try ISO.`21320`.`1`.Archive.Record(path: path, metadata: metadata)
        } catch {
            throw .archive(error)
        }
        var compressor = compression == .enabled ? IETF.RFC.`1951`.Compressor() : nil
        let method: ISO.`21320`.`1`.Compression.Method = compression == .enabled ? .deflate : .stored
        record.method = method.rawValue
        record.flags |= ISO.`21320`.`1`.Archive.Record.deferred
        do throws(Destination.Failure) { record = try await open(record, fields: record.stated) } catch { throw .destination(error) }
        var checksum = CRC<UInt32>(.v42)
        var isEnded = false
        while !isEnded {
            let read: (bytes: [Byte], value: Reader.End?)
            do throws(Reader.Failure) {
                read = try await [Byte].filled(capacity: Self.piece) { output throws(Reader.Failure) in
                    try await reader.read(into: &output)
                }
            } catch {
                throw .source(error)
            }
            isEnded = read.value != nil
            checksum.update(read.bytes)
            record.size &+= read.bytes.count
            var stored: [Byte] = []
            if compressor?.update(read.bytes, into: &stored) == nil { stored = read.bytes }
            if isEnded { compressor?.finish(into: &stored) }
            record.compressed &+= stored.count
            do throws(Destination.Failure) { try await write(stored) } catch { throw .destination(error) }
        }
        record.checksum = checksum.value
        do throws(Destination.Failure) { try await describe(record) } catch { throw .destination(error) }
        isBroken = false
    }

    public mutating func copy<Fault>(
        _ entry: ISO.`21320`.`1`.Archive.Directory.Entry,
        from source: ISO.`21320`.`1`.Archive.Source<Fault>
    ) async throws(ISO.`21320`.`1`.Archive.Failure<Fault, Destination.Failure>) {
        let local: (fields: [ISO.`21320`.`1`.Field], data: Range<Int>)
        do throws(ISO.`21320`.`1`.Archive.Failure<Fault, Never>) { local = try await source.local(entry) } catch {
            throw error.widened()
        }
        do throws(ISO.`21320`.`1`.Archive.Error) {
            try check()
            try ISO.`21320`.`1`.Archive.Record.check(entry.record.stated)
            try ISO.`21320`.`1`.Archive.Record.check(local.fields)
        } catch {
            throw .archive(error)
        }
        do throws(Destination.Failure) {
            try await place(entry.record.copied, fields: local.fields)
        } catch {
            throw .destination(error)
        }
        var rest = local.data
        while !rest.isEmpty {
            let bytes: [Byte]
            do throws(ISO.`21320`.`1`.Archive.Failure<Fault, Never>) {
                bytes = try await source.bytes(in: rest.prefix(Self.piece))
            } catch {
                throw error.widened()
            }
            do throws(Destination.Failure) { try await write(bytes) } catch { throw .destination(error) }
            rest = rest.dropFirst(Self.piece)
        }
        isBroken = false
    }

    public consuming func finish(
        comment: [Byte] = []
    ) async throws(ISO.`21320`.`1`.Archive.Failure<Never, Destination.Failure>) {
        do throws(ISO.`21320`.`1`.Archive.Interruption<Never, Destination.Failure>) { try await end(comment: comment) } catch {
            throw ISO.`21320`.`1`.Archive.Failure(error)
        }
    }

    package consuming func end(
        comment: [Byte]
    ) async throws(ISO.`21320`.`1`.Archive.Interruption<Never, Destination.Failure>) {
        do throws(ISO.`21320`.`1`.Archive.Error) {
            try check()
            try ISO.`21320`.`1`.Archive.check(comment: comment)
        } catch {
            await destination.close()
            throw .archive(error)
        }
        var output: [UInt8] = []
        var size = 0
        for record in layout.records {
            let start = output.count
            record.writeCentral(to: &output)
            size &+= output.count - start
            guard output.count >= Self.piece else { continue }
            let bytes = output.map(Byte.init(bitPattern:))
            output.removeAll(keepingCapacity: true)
            do throws(Destination.Failure) { try await destination.write(bytes.span) } catch {
                await destination.close()
                throw .destination(error)
            }
        }
        layout.end(size: size).write(comment: comment.map(\.underlying), to: &output)
        let bytes = output.map(Byte.init(bitPattern:))
        do throws(Destination.Failure) { try await destination.finish(bytes.span, ()) } catch { throw .destination(error) }
    }

    public consuming func close() async { await destination.close() }
}

extension ISO.`21320`.`1`.Archive.Writer where Destination: ~Copyable {

    func check() throws(ISO.`21320`.`1`.Archive.Error) {
        guard !isBroken else { throw .unfinished }
    }

    mutating func write(_ bytes: [Byte]) async throws(Destination.Failure) {
        guard !bytes.isEmpty else { return }
        try await destination.write(bytes.span)
    }

    mutating func place(
        _ record: ISO.`21320`.`1`.Archive.Record,
        fields: [ISO.`21320`.`1`.Field]
    ) async throws(Destination.Failure) {
        isBroken = true
        var header: [UInt8] = []
        layout.place(record, fields: fields, in: &header)
        try await write(header.map(Byte.init(bitPattern:)))
    }

    mutating func open(
        _ record: ISO.`21320`.`1`.Archive.Record,
        fields: [ISO.`21320`.`1`.Field]
    ) async throws(Destination.Failure) -> ISO.`21320`.`1`.Archive.Record {
        isBroken = true
        var header: [UInt8] = []
        let record = layout.open(record, fields: fields, in: &header)
        try await write(header.map(Byte.init(bitPattern:)))
        return record
    }

    mutating func describe(_ record: ISO.`21320`.`1`.Archive.Record) async throws(Destination.Failure) {
        var descriptor: [UInt8] = []
        layout.complete(record, in: &descriptor)
        try await write(descriptor.map(Byte.init(bitPattern:)))
    }
}
