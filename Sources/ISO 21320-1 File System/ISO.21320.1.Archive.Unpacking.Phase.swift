#if FileSystem
    import ISO_21320_1

    extension ISO.`21320`.`1`.Archive.Unpacking {

        enum Phase: CaseIterable {
            case folders
            case files
            case clearing
            case links
        }
    }

    extension ISO.`21320`.`1`.Archive.Unpacking.Phase {

        var kind: ISO.`21320`.`1`.Mode.Kind {
            switch self {
            case .folders: .directory
            case .files: .file
            case .clearing, .links: .symbolicLink
            }
        }
    }
#endif
