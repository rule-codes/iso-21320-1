#if FileSystem
    import ISO_21320_1

    extension ISO.`21320`.`1`.Archive.Unpacking {

        struct Place {
            let name: ISO.`21320`.`1`.Name
            let kind: ISO.`21320`.`1`.Mode.Kind
            let target: Swift.String
        }
    }
#endif
