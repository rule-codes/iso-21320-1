public import Byte

extension ISO.`21320`.`1` {

    @frozen public struct Archive {

        private var entries: [Entry]

        private var comment: [Byte]

        public init() {
            self.entries = []
            self.comment = []
        }
    }
}

extension ISO.`21320`.`1`.Archive {

    public mutating func add(
        path: ISO.`21320`.`1`.Name,
        data: [UInt8],
        compression: ISO.`21320`.`1`.Compression.Setting = .enabled,
        metadata: ISO.`21320`.`1`.Metadata? = nil
    ) throws(ISO.`21320`.`1`.Archive.Error) {
        entries.append(try Entry(path: path, data: data, compression: compression, metadata: metadata))
    }

    public mutating func add(
        path: ISO.`21320`.`1`.Name,
        content: String,
        compression: ISO.`21320`.`1`.Compression.Setting = .enabled,
        metadata: ISO.`21320`.`1`.Metadata? = nil
    ) throws(ISO.`21320`.`1`.Archive.Error) {
        try add(path: path, data: Array(content.utf8), compression: compression, metadata: metadata)
    }

    public mutating func add(
        path: ISO.`21320`.`1`.Name,
        payload: ISO.`21320`.`1`.Archive.Payload,
        metadata: ISO.`21320`.`1`.Metadata? = nil
    ) throws(ISO.`21320`.`1`.Archive.Error) {
        entries.append(Entry(record: try Record(path: path, metadata: metadata), payload: payload))
    }

    public mutating func copy(
        _ entry: ISO.`21320`.`1`.Archive.Directory.Entry,
        from directory: ISO.`21320`.`1`.Archive.Directory
    ) throws(ISO.`21320`.`1`.Archive.Failure<Never, Never>) {
        let local: (fields: [ISO.`21320`.`1`.Field], data: Range<Int>)
        do throws(ISO.`21320`.`1`.Archive.Directory.Error) { local = try directory.local(entry) } catch { throw .directory(error) }
        do throws(ISO.`21320`.`1`.Archive.Error) {
            try Record.check(entry.record.stated)
            try Record.check(local.fields)
        } catch {
            throw .archive(error)
        }
        let data = ISO.`21320`.`1`.Archive.Directory.slice(of: directory.bytes, in: local.data)
        entries.append(Entry(record: entry.record.copied, fields: local.fields, data: Array(data)))
    }

    public mutating func annotate(_ comment: [Byte]) throws(ISO.`21320`.`1`.Archive.Error) {
        try Self.check(comment: comment)
        self.comment = comment
    }

    public consuming func finalize() -> [UInt8] {
        var output: [UInt8] = []
        var layout = Layout()
        layout.records.reserveCapacity(entries.count)
        for entry in entries {
            layout.place(entry.record, fields: entry.fields, in: &output)
            output.append(contentsOf: entry.data.lazy.map({ $0.underlying }))
        }
        let start = output.count
        for record in layout.records { record.writeCentral(to: &output) }
        layout.end(size: output.count - start).write(comment: comment.map({ $0.underlying }), to: &output)
        return output
    }

    static func check(comment: [Byte]) throws(ISO.`21320`.`1`.Archive.Error) {
        guard comment.count <= Int(UInt16.max) else { throw .comment(length: comment.count) }
        typealias Directory = ISO.`21320`.`1`.Archive.Directory
        for start in comment.indices where Directory.integer(in: comment, at: start) as UInt32? == Directory.signature.end {
            throw .signature
        }
    }

    static func metadata(for path: ISO.`21320`.`1`.Name) -> ISO.`21320`.`1`.Metadata {
        ISO.`21320`.`1`.Metadata(
            timestamp: ISO.`21320`.`1`.Timestamp(nearest: 0),
            mode: path.namesDirectory
                ? ISO.`21320`.`1`.Mode(kind: .directory, permissions: 0o755)
                : ISO.`21320`.`1`.Mode(kind: .file, permissions: 0o644)
        )
    }
}
