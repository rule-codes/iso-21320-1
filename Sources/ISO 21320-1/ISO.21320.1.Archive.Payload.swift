public import Byte
import CRC
public import Cardinal
import IETF_RFC_1951

extension ISO.`21320`.`1`.Archive {

    @frozen public struct Payload: Hashable {

        public let compression: ISO.`21320`.`1`.Compression.Method

        public let checksum: UInt32

        public let size: Cardinal

        public let bytes: [Byte]

        public init(
            compression: ISO.`21320`.`1`.Compression.Method,
            checksum: UInt32,
            size: Cardinal,
            bytes: [Byte]
        ) throws(ISO.`21320`.`1`.Archive.Payload.Error) {
            let length = Cardinal(counting: bytes)
            switch compression {
            case .stored:
                guard size == length else { throw .size(stated: size, length: length) }
                let found = CRC<UInt32>.checksum(bytes.lazy.map({ $0.underlying }), .v42)
                guard checksum == found else { throw .checksum(stated: checksum, found: found) }

            case .deflate:
                guard !bytes.isEmpty else { throw .size(stated: size, length: length) }
            }
            self.init(unchecked: compression, checksum: checksum, size: size, bytes: bytes)
        }

        init(
            unchecked compression: ISO.`21320`.`1`.Compression.Method,
            checksum: UInt32,
            size: Cardinal,
            bytes: [Byte]
        ) {
            self.compression = compression
            self.checksum = checksum
            self.size = size
            self.bytes = bytes
        }
    }
}

extension ISO.`21320`.`1`.Archive.Payload: Sendable {}

extension ISO.`21320`.`1`.Archive.Payload {

    public init(compressing content: [Byte], compression: ISO.`21320`.`1`.Compression.Setting = .enabled) {
        self.init(deflating: content, compression: compression)
    }

    init(deflating content: some Swift.Collection<Byte>, compression: ISO.`21320`.`1`.Compression.Setting) {
        var method = ISO.`21320`.`1`.Compression.Method.stored
        var bytes: [Byte]?
        if compression == .enabled && !content.isEmpty {
            let deflated = IETF.RFC.`1951`.compress(content, level: .balanced)
            if deflated.count < content.count {
                bytes = deflated
                method = .deflate
            }
        }
        // SOURCE: PKWARE APPNOTE 4.4.7, the CRC-32 of the uncompressed data.
        self.init(
            unchecked: method,
            checksum: CRC<UInt32>.checksum(content.lazy.map({ $0.underlying }), .v42),
            size: Cardinal(counting: content),
            bytes: bytes ?? Array(content)
        )
    }
}
