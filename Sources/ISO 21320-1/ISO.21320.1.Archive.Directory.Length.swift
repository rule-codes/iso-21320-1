extension ISO.`21320`.`1`.Archive.Directory {

    // SOURCE: PKWARE APPNOTE 4.3.7, 4.3.12 and 4.3.14 to 4.3.16, the fixed part of each record.
    enum Length {
    }
}

extension ISO.`21320`.`1`.Archive.Directory.Length {
    static let end = 22
    static let central = 46
    static let local = 30
    static let wide = 56
    static let locator = 20
}
