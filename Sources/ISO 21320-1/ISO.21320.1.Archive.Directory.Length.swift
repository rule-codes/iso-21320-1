extension ISO.`21320`.`1`.Archive.Directory {

    // SOURCE: PKWARE APPNOTE 4.3.7, 4.3.12 and 4.3.14 to 4.3.16, the fixed part of each record.
    enum Length {
    }
}

extension ISO.`21320`.`1`.Archive.Directory.Length {
    static var end: Int { 22 }
    static var central: Int { 46 }
    static var local: Int { 30 }
    static var wide: Int { 56 }
    static var locator: Int { 20 }
}
