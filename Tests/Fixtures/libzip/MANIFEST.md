# Archives of libzip

The archives are every `*.zip` under `regress/` of [nih-at/libzip](https://github.com/nih-at/libzip) at commit
`cec7f0b1df8b73e609bff5992ad680e21a43fafa` (25 December 2026), unchanged. `LICENSE` beside them is libzip's.

`verdicts.tsv` holds a line per archive. The two libzip columns were made by libzip built at that commit with zlib, bzip2,
liblzma and zstd: it opens the archive, without and with `ZIP_CHECKCONS`, and reads every entry, without a password.
`reads n` is the number of entries it read; `refuses` is a failure at open or at an entry. The column of this package is the
entry count, or the case of the error it throws. A line has a reason exactly where the package and the first libzip column
differ.
