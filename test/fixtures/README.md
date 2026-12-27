# Manga archive test fixtures

`libarchive_rar5_compressed.rar` is a 436-byte RAR5 fixture containing
`test.bin` (1200 bytes), taken from the libarchive test suite
(`libarchive/test/test_read_format_rar5_compressed.rar.uu`, libarchive 3.8.9,
BSD-2-Clause; see `third_party/libarchive/COPYING`). It verifies the FFI
libarchive RAR5 path. RAR4/CBZ fixtures for the other tests are generated in
memory by `test/manga_test_support.dart`.
