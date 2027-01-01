import Byte

extension ISO.`21320`.`1`.Archive {

    @usableFromInline struct Entry: Sendable {
        let record: ISO.`21320`.`1`.Archive.Record
        let fields: [ISO.`21320`.`1`.Field]
        let data: [Byte]
    }
}

extension ISO.`21320`.`1`.Archive.Entry {

    init(
        path: ISO.`21320`.`1`.Name,
        data: [UInt8],
        compression: ISO.`21320`.`1`.Compression.Setting,
        metadata: ISO.`21320`.`1`.Metadata?
    ) throws(ISO.`21320`.`1`.Archive.Error) {
        let record = try ISO.`21320`.`1`.Archive.Record(path: path, metadata: metadata)
        let payload = ISO.`21320`.`1`.Archive.Payload(
            deflating: data.lazy.map(Byte.init(bitPattern:)),
            compression: compression
        )
        self.init(record: record, payload: payload)
    }

    init(record: ISO.`21320`.`1`.Archive.Record, payload: ISO.`21320`.`1`.Archive.Payload) {
        let record = ISO.`21320`.`1`.Archive.Record(record, holding: payload)
        self.init(record: record, fields: record.stated, data: payload.bytes)
    }
}
