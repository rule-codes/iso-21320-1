public import Cardinal

extension ISO.`21320`.`1`.Archive.Payload {

    @frozen public enum Error: Swift::Error, Hashable {

        case size(stated: Cardinal, length: Cardinal)

        case checksum(stated: UInt32, found: UInt32)
    }
}
