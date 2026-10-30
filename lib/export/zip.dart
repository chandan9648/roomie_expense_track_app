/// A minimal ZIP writer ("stored", no compression) — just enough to package an
/// `.xlsx`, which is a ZIP of XML parts. Ported 1:1 from the web app's
/// dependency-free `zip.ts`.
library;

import 'dart:convert';
import 'dart:typed_data';

List<int>? _crcTable;

List<int> _table() {
  if (_crcTable != null) return _crcTable!;
  final table = List<int>.filled(256, 0);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var bit = 0; bit < 8; bit++) {
      c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1;
    }
    table[i] = c & 0xffffffff;
  }
  _crcTable = table;
  return table;
}

int crc32(List<int> bytes) {
  final table = _table();
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc = table[(crc ^ b) & 0xff] ^ (crc >> 8);
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

class ZipEntry {
  const ZipEntry(this.name, this.data);
  final String name;
  final Uint8List data;
}

class _Prepared {
  _Prepared(this.name, this.data, this.crc);
  final Uint8List name;
  final Uint8List data;
  final int crc;
  int offset = 0;
}

Uint8List zipSync(List<ZipEntry> entries, [DateTime? now]) {
  final date = now ?? DateTime.now();
  // Seconds have two-second resolution in the DOS format, hence the halving.
  final dosTime = (date.hour << 11) | (date.minute << 5) | (date.second ~/ 2);
  final dosDate = (((date.year < 1980 ? 1980 : date.year) - 1980) << 9) |
      (date.month << 5) |
      date.day;

  final prepared = entries
      .map((e) => _Prepared(Uint8List.fromList(utf8.encode(e.name)), e.data, crc32(e.data)))
      .toList();

  final out = BytesBuilder(copy: false);
  var at = 0;
  void u16(int v) {
    out.add([v & 0xff, (v >> 8) & 0xff]);
    at += 2;
  }

  void u32(int v) {
    out.add([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);
    at += 4;
  }

  void bytes(Uint8List v) {
    out.add(v);
    at += v.length;
  }

  for (final entry in prepared) {
    entry.offset = at;
    u32(0x04034b50); // local file header signature
    u16(20); // version needed to extract
    u16(0x0800); // flags: names are UTF-8
    u16(0); // method: stored
    u16(dosTime);
    u16(dosDate);
    u32(entry.crc);
    u32(entry.data.length);
    u32(entry.data.length);
    u16(entry.name.length);
    u16(0);
    bytes(entry.name);
    bytes(entry.data);
  }

  final centralStart = at;
  for (final entry in prepared) {
    u32(0x02014b50); // central directory header signature
    u16(20);
    u16(20);
    u16(0x0800);
    u16(0);
    u16(dosTime);
    u16(dosDate);
    u32(entry.crc);
    u32(entry.data.length);
    u32(entry.data.length);
    u16(entry.name.length);
    u16(0);
    u16(0);
    u16(0);
    u16(0);
    u32(0);
    u32(entry.offset);
    bytes(entry.name);
  }

  final centralEnd = at;
  u32(0x06054b50); // end of central directory signature
  u16(0);
  u16(0);
  u16(prepared.length);
  u16(prepared.length);
  u32(centralEnd - centralStart);
  u32(centralStart);
  u16(0);

  return out.toBytes();
}
