# iso-21320-1

Use this package when you need to read or write ZIP archives as the document container file of ISO/IEC 21320-1.

Class: standard.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €1,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/iso-21320-1", branch: "main")`
- `.product(name: "ISO 21320-1", package: "iso-21320-1")`
- `.product(name: "ISO 21320-1 File System", package: "iso-21320-1")`, which needs `traits: ["FileSystem"]` on the `.package` line

Module `Either` here has the same name as the one of pointfreeco/swift-prelude; to use both, write:

`.product(name: "Either", package: "swift-prelude", moduleAliases: ["Either": "PointFreeEither"])`

Module `Lazy` here has the same name as the one of guillermomuntaner/Burritos; to use both, write:

`.product(name: "Burritos", package: "Burritos", moduleAliases: ["Lazy": "BurritosLazy"])`

Module `Storage` here has the same name as the one of supabase/supabase-swift; to use both, write:

`.product(name: "Storage", package: "supabase-swift", moduleAliases: ["Storage": "SupabaseStorage"])`

Module `Tagged` here has the same name as the one of pointfreeco/swift-tagged; to use both, write:

`.product(name: "Tagged", package: "swift-tagged", moduleAliases: ["Tagged": "PointFreeTagged"])`

## Products

- `ISO 21320-1` (library)
- `ISO 21320-1 File System` (library)

## Traits

- `FileSystem`

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Interface

### ISO_21320_1

- `ISO.21320.1` (enum)
- `ISO.21320.1.Archive` (struct)
- `ISO.21320.1.Archive.Directory` (struct)
- `ISO.21320.1.Archive.Directory.Entry` (struct)
- `ISO.21320.1.Archive.Directory.Error` (enum)
- `ISO.21320.1.Archive.Directory.Header` (enum)
- `ISO.21320.1.Archive.Error` (enum)
- `ISO.21320.1.Archive.Failure` (enum)
- `ISO.21320.1.Archive.Source` (struct)
- `ISO.21320.1.Archive.Source.Reader` (struct)
- `ISO.21320.1.Archive.Source.Reader.Failure` (typealias)
- `ISO.21320.1.Archive.Writer` (struct)
- `ISO.21320.1.Compression` (enum)
- `ISO.21320.1.Compression.Method` (enum)
- `ISO.21320.1.Compression.Setting` (enum)
- `ISO.21320.1.Field` (struct)
- `ISO.21320.1.Metadata` (struct)
- `ISO.21320.1.Mode` (struct)
- `ISO.21320.1.Mode.Kind` (enum)
- `ISO.21320.1.Name` (struct)
- `ISO.21320.1.Timestamp` (struct)
- `ISO.21320.1.Timestamp.Error` (enum)

### ISO_21320_1_File_System

- `ISO.21320.1.Archive.Disk` (enum)
- `ISO.21320.1.Archive.Disk.Error` (enum)
- `ISO.21320.1.Archive.Packing` (enum)
- `ISO.21320.1.Archive.Packing.Error` (enum)
- `ISO.21320.1.Archive.Packing.Options` (struct)
- `ISO.21320.1.Archive.Unpacking` (enum)
- `ISO.21320.1.Archive.Unpacking.Error` (enum)
- `ISO.21320.1.Archive.Unpacking.Existing` (enum)
- `ISO.21320.1.Archive.Unpacking.Failure` (struct)
- `ISO.21320.1.Archive.Unpacking.Limits` (struct)
- `ISO.21320.1.Archive.Unpacking.Links` (enum)
- `ISO.21320.1.Archive.Unpacking.Names` (enum)
- `ISO.21320.1.Archive.Unpacking.Options` (struct)
