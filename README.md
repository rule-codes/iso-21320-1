# iso-21320-1

Use this package when you need to read or write ZIP archives as the document container file of ISO/IEC 21320-1.

Class: standard.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €1,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/iso-21320-1", branch: "main")`
- `.product(name: "ISO 21320-1", package: "iso-21320-1")`

For directories and files, ask for the trait `FileSystem`:

- `.package(url: "https://github.com/rule-codes/iso-21320-1", branch: "main", traits: ["FileSystem"])`
- `.product(name: "ISO 21320-1 File System", package: "iso-21320-1")`

## Products

- `ISO 21320-1` (library)
- `ISO 21320-1 File System` (library, trait `FileSystem`)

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
- `ISO.21320.1.Archive.Error` (enum)
- `ISO.21320.1.Compression` (enum)
- `ISO.21320.1.Compression.Method` (enum)
- `ISO.21320.1.Compression.Setting` (enum)
- `ISO.21320.1.Name` (struct)
