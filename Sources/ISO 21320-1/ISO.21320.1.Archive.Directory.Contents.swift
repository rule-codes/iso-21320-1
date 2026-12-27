import Byte
import CRC
import IETF_RFC_1951

extension ISO.`21320`.`1`.Archive.Directory {

    struct Contents {
        private var rest: Range<Int>
        private let entry: ISO.`21320`.`1`.Archive.Directory.Entry
        private var decompressor: IETF.RFC.`1951`.Decompressor?
        private var checksum = CRC<UInt32>(.v42)
        private var given = 0

        init(_ entry: ISO.`21320`.`1`.Archive.Directory.Entry, in range: Range<Int>) {
            self.entry = entry
            self.rest = range
            self.decompressor = entry.compression == .deflate ? IETF.RFC.`1951`.Decompressor() : nil
        }
    }
}

extension ISO.`21320`.`1`.Archive.Directory.Contents {

    static let piece = (deflate: 1 << 12, stored: 1 << 16)

    var wanted: Range<Int>? {
        guard !rest.isEmpty, decompressor?.isFinished != true else { return nil }
        return decompressor == nil ? rest.prefix(Self.piece.stored) : rest.prefix(Self.piece.deflate)
    }

    mutating func take(
        _ bytes: [Byte],
        into output: inout [Byte]
    ) throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        guard let range = wanted else { return }
        let start = output.count
        do throws(IETF.RFC.`1951`.Error) {
            if try decompressor?.update(bytes, into: &output) == nil { output.append(contentsOf: bytes) }
        } catch {
            throw .deflate(error)
        }
        given &+= output.count - start
        guard given <= entry.size else { throw .size(expected: entry.size, found: given) }
        checksum.update(output.dropFirst(start))
        rest = rest.dropFirst(range.count)
    }

    func finish() throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        do throws(IETF.RFC.`1951`.Error) { try decompressor?.finish() } catch { throw .deflate(error) }
        guard given == entry.size else { throw .size(expected: entry.size, found: given) }
        guard checksum.value == entry.checksum else {
            throw .checksum(expected: entry.checksum, found: checksum.value)
        }
    }
}
