/// EPG (programme guide) tests (plan 21 / 24): the ARIB STD-B24
/// decoder, the EPG / logo payload parsers, the acquisition
/// request format at the service boundary, and the guide screen.
///
/// All fixtures are synthetic, built in this file: no broadcast
/// programme data is stored in the repository.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/auto_record_policy.dart';
import 'package:tmhb/ui/epg_screen.dart';
import 'package:tmhb/ui/format.dart';
import 'package:tmhb/ui/live_screen.dart';

// ---------------------------------------------------------------------------
// Synthetic EPG plaintext builder
// ---------------------------------------------------------------------------

const _channel = Channel(
  broadcastingType: 2,
  networkId: 0x1111,
  transportStreamId: 0x2222,
  serviceId: 0x3333,
  serviceType: 1,
  channelNumber: 1,
  serviceName: 'テスト局',
);

/// B24 bytes of 「テレビ」 (LS3R + GR katakana), verified against
/// the reference decoder.
const _titleTv = [0x1b, 0x7c, 0xc6, 0xec, 0xd3];

/// B24 bytes of 「番組内容」 (GL kanji pairs).
const _labelContent = [0x48, 0x56, 0x41, 0x48, 0x46, 0x62, 0x4d, 0x46];

/// B24 bytes of 「番組」.
const _valueContent = [0x48, 0x56, 0x41, 0x48];

Uint8List _descriptor(int tag, List<int> body) =>
    Uint8List.fromList([tag, body.length, ...body]);

Uint8List _shortEvent(List<int> name, List<int> text) {
  return _descriptor(0x4d, [
    0x6a, 0x70, 0x6e, // 'jpn'
    name.length, ...name,
    text.length, ...text,
  ]);
}

Uint8List _extendedEvent(List<int> label, List<int> value) {
  final items = <int>[
    label.length, ...label,
    value.length, ...value,
  ];
  return _descriptor(0x4e, [
    0x00, // descriptor_number 0, last 0
    0x6a, 0x70, 0x6e,
    items.length, ...items,
    0, // text length
  ]);
}

Uint8List _event({
  required int id,
  required int mjd,
  required List<int> timeBcd,
  required List<int> durationBcd,
  List<int> descriptors = const [],
}) {
  final out = BytesBuilder();
  out.add([id >> 8, id & 0xff, mjd >> 8, mjd & 0xff]);
  out.add(timeBcd);
  out.add(durationBcd);
  out.add([descriptors.length >> 8, descriptors.length & 0xff]);
  out.add(descriptors);
  return out.toBytes();
}

/// CRC-32/MPEG-2, written independently of the parser's copy so
/// the fixture builder and the parser cross-check each other.
int _crc32Mpeg(List<int> data) {
  var crc = 0xffffffff;
  for (final byte in data) {
    crc ^= byte << 24;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 0x80000000) != 0
          ? ((crc << 1) ^ 0x04c11db7) & 0xffffffff
          : (crc << 1) & 0xffffffff;
    }
  }
  return crc;
}

/// One EIT section for the synthetic channel, in the real layout
/// (plan 22): 14-byte header, events, trailing CRC-32/MPEG-2.
Uint8List _section({
  required int tableId,
  required int sectionNumber,
  required List<int> eventsBytes,
}) {
  final out = BytesBuilder();
  final sectionLength = 11 + eventsBytes.length + 4;
  out.add([tableId]);
  out.add([0xb0 | ((sectionLength >> 8) & 0x0f), sectionLength & 0xff]);
  out.add([0x33, 0x33]); // +3 serviceId
  out.add([0xc1]); // +5 version 0, current
  out.add([sectionNumber, 0x3f]); // +6 section_number, last
  out.add([0x22, 0x22]); // +8 transportStreamId
  out.add([0x11, 0x11]); // +10 originalNetworkId
  out.add([0x3f, 0x50]); // +12 segment last, last table id
  out.add(eventsBytes);
  final crc = _crc32Mpeg(out.toBytes());
  out.add([(crc >> 24) & 0xff, (crc >> 16) & 0xff, (crc >> 8) & 0xff, crc & 0xff]);
  return out.toBytes();
}

/// Two events on 2026-11-16 (MJD 61360), carried the ARIB way:
/// a basic section (0x50) with the 0x4D/0x54 side and an extended
/// section (0x58) with the 0x4E side, listing the SAME events —
/// a titled 09:55-10:25 event and a no-information 10:25 event.
/// The parser must merge the copies into two guide events.
Uint8List syntheticPlaintext() {
  final ev1Basic = _event(
    id: 0x101,
    mjd: 61360,
    timeBcd: [0x09, 0x55, 0x00],
    durationBcd: [0x00, 0x30, 0x00],
    descriptors: [
      ..._shortEvent(_titleTv, const []),
      ..._descriptor(0x54, [0x70]),
    ],
  );
  final ev1Extended = _event(
    id: 0x101,
    mjd: 61360,
    timeBcd: [0x09, 0x55, 0x00],
    durationBcd: [0x00, 0x30, 0x00],
    descriptors: [
      ..._extendedEvent(_labelContent, _valueContent),
    ],
  );
  final ev2 = _event(
    id: 0x102,
    mjd: 61360,
    timeBcd: [0x10, 0x25, 0x00],
    durationBcd: [0x00, 0x05, 0x00],
  );
  return Uint8List.fromList([
    ..._section(
        tableId: 0x50, sectionNumber: 32, eventsBytes: [...ev1Basic, ...ev2]),
    ..._section(
        tableId: 0x58,
        sectionNumber: 32,
        eventsBytes: [...ev1Extended, ...ev2]),
  ]);
}

/// Wraps a plaintext the way the device does: zlib, then XOR.
List<int> wrapEpgResponse(List<int> plain) {
  final zipped = ZLibEncoder().convert(plain);
  return zipped.map((b) => b ^ epgXorKey).toList();
}

/// Builds a synthetic EPG version table (plan 24): a 12-byte
/// header (the record count, at +8, covers every record), one
/// 144-byte record per service (triple + 0xc000 flags + zeroed
/// version blocks) and a trailing 8-byte block-less record (a
/// service with no EPG, as on the measured units).
List<int> versionTableOf(List<EpgServiceRef> services) {
  final out = BytesBuilder();
  final header = List.filled(12, 0);
  final count = services.length + 1;
  header[8] = count >> 8;
  header[9] = count & 0xff;
  out.add(header);
  for (final s in services) {
    out.add([
      s.networkId >> 8, s.networkId & 0xff,
      s.transportStreamId >> 8, s.transportStreamId & 0xff,
      s.serviceId >> 8, s.serviceId & 0xff,
      0xc0, 0x00,
    ]);
    out.add(List.filled(136, 0));
  }
  out.add(List.filled(8, 0));
  return out.toBytes();
}

/// Builds a synthetic version table from explicit records:
/// (networkId, transportStreamId, serviceId, flags) tuples laid
/// out back to back at their flags-derived lengths, with the
/// header count set to the record count.
List<int> versionTableWithFlags(
    List<(int, int, int, int)> records) {
  final out = BytesBuilder();
  final header = List.filled(12, 0);
  header[8] = records.length >> 8;
  header[9] = records.length & 0xff;
  out.add(header);
  for (final (nid, tsid, sid, flags) in records) {
    out.add([
      nid >> 8, nid & 0xff,
      tsid >> 8, tsid & 0xff,
      sid >> 8, sid & 0xff,
      flags >> 8, flags & 0xff,
    ]);
    final blocks =
        (flags & 0x8000 != 0 ? 1 : 0) + (flags & 0x4000 != 0 ? 1 : 0);
    out.add(List.filled(68 * blocks, 0));
  }
  return out.toBytes();
}

// ---------------------------------------------------------------------------
// Synthetic logo file builder
// ---------------------------------------------------------------------------

Uint8List _logoRecord(int serviceId, List<int>? png) {
  final body = BytesBuilder();
  final total = 20 + (png?.length ?? 0);
  body.add([
    0, 0, total >> 8, total & 0xff, // decompressed length
    0, 0, 1, 0, 0, 0x2a, // variant / index bytes
    0, 0, 0, 0,
    serviceId >> 8, serviceId & 0xff,
    0, 0,
    (png?.length ?? 0) >> 8, (png?.length ?? 0) & 0xff,
  ]);
  if (png != null) body.add(png);
  return body.toBytes();
}

List<int> syntheticLogoFile() {
  final png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3];
  final out = BytesBuilder();
  out.add(ZLibEncoder().convert([7, 225, 10, 24, 11, 10, 28, 0])); // header
  out.add(ZLibEncoder().convert(_logoRecord(0x3333, png)));
  out.add(ZLibEncoder().convert(_logoRecord(0x4444, null)));
  return out.toBytes().map((b) => b ^ epgXorKey).toList();
}

/// A synthetic 64x36 palette PNG (color type 3, bit depth 8,
/// pixel indices 0..64) with NO PLTE chunk — the exact shape the
/// real unit returns for every channel logo (measured 2026-12-02:
/// chunk sequence IHDR, IDAT, IEND only, which the image codec
/// rejects because PLTE is mandatory for color type 3).
final palettelessLogoPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAEAAAAAkCAMAAAAO0sygAAAArklEQVR4nKXLRWLCAAAAwQ0EghMs'
  'OASrQIu0eIX+/1V9xM59IMhkw1w+KhRL5Uq1Vo8bzVa7k3R7/cFwNJ5M09l8sVw9Pb+8rjdv79vd'
  '/vDxeTydL9fb/ev75/dh/x/2I3+A/BnkzyJ/iPw55M8jf4T8BeQvIn8J+cvIX0H+KvLXkL+O/DHy'
  'N5C/ifwt5G8jfwf5E+TvIn8P+fvIP0D+IfKPkH+M/BPknyJ/ivyzfzd/If3M3b8BAAAAAElFTkSu'
  'QmCC',
);

List<int> logoFileWithPng(List<int> png) {
  final out = BytesBuilder();
  out.add(ZLibEncoder().convert([7, 225, 10, 24, 11, 10, 28, 0])); // header
  out.add(ZLibEncoder().convert(_logoRecord(0x3333, png)));
  out.add(ZLibEncoder().convert(_logoRecord(0x4444, null)));
  return out.toBytes().map((b) => b ^ epgXorKey).toList();
}

/// Walks a PNG's chunks, returning (type, length) pairs in order.
List<(String, int)> pngChunks(List<int> png) {
  final chunks = <(String, int)>[];
  var pos = 8;
  while (pos + 8 <= png.length) {
    final len = (png[pos] << 24) |
        (png[pos + 1] << 16) |
        (png[pos + 2] << 8) |
        png[pos + 3];
    chunks.add((String.fromCharCodes(png.sublist(pos + 4, pos + 8)), len));
    pos += 12 + len;
  }
  return chunks;
}

/// Returns the data bytes of the first chunk of [type] in [png].
Uint8List pngChunkData(List<int> png, String type) {
  var pos = 8;
  while (pos + 8 <= png.length) {
    final len = (png[pos] << 24) |
        (png[pos + 1] << 16) |
        (png[pos + 2] << 8) |
        png[pos + 3];
    if (String.fromCharCodes(png.sublist(pos + 4, pos + 8)) == type) {
      return Uint8List.fromList(png.sublist(pos + 8, pos + 8 + len));
    }
    pos += 12 + len;
  }
  throw StateError('chunk $type not found');
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('ARIB STD-B24 decoder', () {
    test('GL kanji pairs', () {
      expect(decodeAribB24(_labelContent), '番組内容');
    });

    test('SS3 single-shifts to the katakana set for one character', () {
      expect(decodeAribB24([0x1d, 0x46]), 'テ');
    });

    test('LS3R invokes G3 (katakana) into GR', () {
      expect(decodeAribB24(_titleTv), 'テレビ');
    });

    test('additional symbols decode to the enclosed ideograph', () {
      expect(decodeAribB24([0x1b, 0x24, 0x3b, 0x7a, 0x56]), '🈑');
    });

    test('alnum is fullwidth at the standard size', () {
      expect(decodeAribB24([0x0e, 0x41, 0x31, 0x0f]), 'Ａ１');
    });

    test('GR defaults to the hiragana set', () {
      expect(decodeAribB24([0xa4]), 'い');
    });

    test('undecodable input degrades, never throws', () {
      expect(decodeAribB24([0x1b]), '');
      expect(decodeAribB24([0x21]), ''); // truncated pair: dropped
      expect(decodeAribB24([0x7e, 0x7e]), '□'); // unmapped cell
    });
  });

  group('broadcast text normalisation (EPG path)', () {
    test('enclosed ideograph marks become bracket labels', () {
      expect(normalizeBroadcastText('ニュース🈑'), 'ニュース[字]');
      expect(normalizeBroadcastText('番組🈟🈞'), '番組[新][再]');
    });
  });

  group('X-DTVToken over binary bodies', () {
    test('known values (SHA-1 over PIN + path + body[:256])', () {
      final body = [
        for (var i = 0; i < 256; i++) i,
        for (var i = 0; i < 44; i++) i,
      ];
      expect(
        TokenProvider.computeTokenBytes('58daf0', '/chEpg/EPGGet', body),
        'bMewukHcBeDzR98CFaWM5QaernU=',
      );
      expect(
        TokenProvider.computeTokenBytes('58daf0', '/chEpg/EPGGet', const []),
        'Xqt+rPF+cp7Umm93PIotmL7gZ4w=',
      );
    });
  });

  group('CRC-32/MPEG-2', () {
    test('known-answer vector', () {
      expect(crc32Mpeg('123456789'.codeUnits), 0x0376e6e7);
    });
  });

  group('EPG plaintext parser', () {
    test('parses sections, merges basic/extended copies, JST times', () {
      final guide = parseEpgGuide(
        syntheticPlaintext(),
        const [_channel],
        broadcastingType: 2,
      );
      expect(guide.services, hasLength(1));
      final events = guide.services.single.events;
      expect(events, hasLength(2));

      final ev = events[0];
      expect(ev.eventId, 0x101);
      // 2026-11-16 09:55 JST = 00:55 UTC.
      expect(ev.start, DateTime.utc(2026, 11, 16, 0, 55));
      expect(ev.duration, const Duration(minutes: 30));
      expect(ev.title, 'テレビ');
      expect(ev.description, '番組');
      expect(ev.genreLevel1, 7);
      expect(ev.genreLevel2, 0);

      expect(events[1].title, isNull);
      expect(guide.eventCount, 2);
      expect(guide.from, DateTime.utc(2026, 11, 16, 0, 55));
    });

    test('a section with a broken CRC is ignored', () {
      final extra = _event(
        id: 0x103,
        mjd: 61360,
        timeBcd: [0x11, 0x00, 0x00],
        durationBcd: [0x00, 0x10, 0x00],
        descriptors: [..._shortEvent(_titleTv, const [])],
      );
      final corrupt = _section(
          tableId: 0x50, sectionNumber: 40, eventsBytes: extra);
      corrupt[20] ^= 0xff; // damage an event byte; the CRC no longer matches
      final plain = Uint8List.fromList([...syntheticPlaintext(), ...corrupt]);
      final guide = parseEpgGuide(plain, const [_channel],
          broadcastingType: 2);
      expect(guide.eventCount, 2);
    });

    test('an extended-only copy keeps its description, title stays null',
        () {
      final ev = _event(
        id: 0x104,
        mjd: 61360,
        timeBcd: [0x12, 0x00, 0x00],
        durationBcd: [0x00, 0x15, 0x00],
        descriptors: [..._extendedEvent(_labelContent, _valueContent)],
      );
      final plain = _section(
          tableId: 0x58, sectionNumber: 48, eventsBytes: ev);
      final guide = parseEpgGuide(plain, const [_channel],
          broadcastingType: 2);
      final event = guide.services.single.events.single;
      expect(event.title, isNull);
      expect(event.description, '番組');
    });

    test('response wrapping round-trips (XOR + zlib)', () {
      final plain = inflateEpgResponse(wrapEpgResponse(syntheticPlaintext()));
      expect(plain, syntheticPlaintext());
    });
  });

  group('channel logo parser', () {
    test('extracts PNGs by serviceId, skipping empty records', () {
      final logos = parseChannelLogos(syntheticLogoFile());
      expect(logos.keys, [0x3333]);
      expect(logos[0x3333]!.sublist(0, 4), [0x89, 0x50, 0x4e, 0x47]);
    });

    test('a palette PNG without PLTE gains the fixed palette and decodes',
        () async {
      // The fixture is the unit's real shape: no PLTE anywhere.
      expect(pngChunks(palettelessLogoPng).map((c) => c.$1),
          ['IHDR', 'IDAT', 'IEND']);
      final logos = parseChannelLogos(logoFileWithPng(palettelessLogoPng));
      final png = logos[0x3333]!;
      // The ARIB common fixed-colour PLTE (256 entries) and its
      // tRNS are inserted before the first IDAT.
      expect(pngChunks(png).map((c) => c.$1),
          ['IHDR', 'PLTE', 'tRNS', 'IDAT', 'IEND']);
      expect(pngChunks(png)[1].$2, 256 * 3);
      expect(pngChunks(png)[2].$2, 128);
      // Spot-check the standard palette (TR-B14 appendix 1 /
      // ITU-T H.763.1 Annex A).
      final plte = pngChunkData(png, 'PLTE');
      List<int> rgbAt(int i) => plte.sublist(i * 3, i * 3 + 3);
      expect(rgbAt(1), [255, 0, 0]);
      expect(rgbAt(7), [255, 255, 255]);
      expect(rgbAt(15), [170, 170, 170]);
      expect(rgbAt(22), [0, 170, 255]);
      expect(rgbAt(36), [85, 170, 255]);
      expect(rgbAt(53), [255, 0, 85]);
      expect(rgbAt(64), [255, 255, 170]);
      expect(rgbAt(86), [0, 170, 255]); // alpha-128 repeat of 22
      expect(rgbAt(127), [255, 255, 85]); // alpha-128 repeat of 63
      // Alpha table: index 8 transparent, 65-127 at alpha 128,
      // the rest opaque.
      final trns = pngChunkData(png, 'tRNS');
      expect(trns[0], 255);
      expect(trns[8], 0);
      expect(trns[64], 255);
      expect(trns[65], 128);
      expect(trns[127], 128);
      // And the codec, which rejects the raw fixture, accepts it.
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 64);
      expect(frame.image.height, 36);
      frame.image.dispose();
      codec.dispose();
    });

    test('a PNG that already has PLTE passes through unchanged', () {
      final once = parseChannelLogos(logoFileWithPng(palettelessLogoPng));
      final twice = parseChannelLogos(logoFileWithPng(once[0x3333]!));
      expect(twice[0x3333], once[0x3333]);
    });
  });

  group('EPGGet request format (plan 24)', () {
    test('version table services are enumerated in table order', () {
      final table = versionTableOf(const [
        EpgServiceRef(0x1111, 0x2222, 0x3333),
        EpgServiceRef(0x4444, 0x5555, 0x6666),
      ]);
      expect(parseEpgVersionServices(table), const [
        EpgServiceRef(0x1111, 0x2222, 0x3333),
        EpgServiceRef(0x4444, 0x5555, 0x6666),
      ]);
    });

    test('a block-less record is walked past, later services still read',
        () {
      // Buffalo FW 4.50 shape (issue 2): a flags 0x0000 record in
      // the middle of the table must not end the enumeration.
      final table = versionTableWithFlags(const [
        (0x1111, 0x2222, 0x3333, 0xc000),
        (0x1111, 0x2222, 0x7777, 0x0000),
        (0x4444, 0x5555, 0x6666, 0xc000),
      ]);
      expect(parseEpgVersionServices(table), const [
        EpgServiceRef(0x1111, 0x2222, 0x3333),
        EpgServiceRef(0x4444, 0x5555, 0x6666),
      ]);
      expect(parseEpgVersionServices(const []), isEmpty);
      expect(parseEpgVersionServices(List.filled(12, 0)), isEmpty);
    });

    test('unknown flag bits stop the enumeration', () {
      final table = versionTableWithFlags(const [
        (0x1111, 0x2222, 0x3333, 0xc000),
        (0x4444, 0x5555, 0x6666, 0xa000), // 0x2000 is not understood
        (0x7777, 0x8888, 0x9999, 0xc000),
      ]);
      expect(parseEpgVersionServices(table),
          const [EpgServiceRef(0x1111, 0x2222, 0x3333)]);
    });

    test('a basic-only record enumerates with hasExtended false', () {
      final table = versionTableWithFlags(const [
        (0x1111, 0x2222, 0x3333, 0x8000),
        (0x4444, 0x5555, 0x6666, 0x4000),
      ]);
      expect(parseEpgVersionServices(table), const [
        EpgServiceRef(0x1111, 0x2222, 0x3333, hasExtended: false),
        EpgServiceRef(0x4444, 0x5555, 0x6666, hasBasic: false),
      ]);
    });

    test('the Buffalo FW 4.50 layout reads every service with a block',
        () {
      // Issue 2's measured table: 3,780 bytes, header count 29 =
      // 21 full records, one block-less record, 3 full records and
      // 4 basic-only records; 28 services have a block.
      final records = <(int, int, int, int)>[
        for (var i = 0; i < 21; i++) (0x4004, 0x4000, 0x100 + i, 0xc000),
        (0x4004, 0x4000, 0x1f0, 0x0000),
        for (var i = 0; i < 3; i++) (0x4004, 0x4000, 0x200 + i, 0xc000),
        for (var i = 0; i < 4; i++) (0x4004, 0x4000, 0x300 + i, 0x8000),
      ];
      final table = versionTableWithFlags(records);
      expect(table.length, 3780);
      final services = parseEpgVersionServices(table);
      expect(services.length, 28);
      expect(services.first, const EpgServiceRef(0x4004, 0x4000, 0x100));
      // The services behind the block-less record are still read.
      expect(services[21], const EpgServiceRef(0x4004, 0x4000, 0x200));
      expect(services.sublist(24), [
        for (var i = 0; i < 4; i++)
          EpgServiceRef(0x4004, 0x4000, 0x300 + i, hasExtended: false),
      ]);
    });

    test('request body sets only the bitmaps a service carries', () {
      final body = buildEpgGetBody(const [
        EpgServiceRef(0x1111, 0x2222, 0x3333, hasExtended: false),
        EpgServiceRef(0x4444, 0x5555, 0x6666, hasBasic: false),
      ]);
      // Basic-only service: basic bitmap set, extended clear.
      expect(body.sublist(8 + 8, 8 + 16), List.filled(8, 0xff));
      expect(body.sublist(8 + 16, 8 + 24), List.filled(8, 0));
      // Extended-only service: basic clear, extended set.
      expect(body.sublist(32 + 8, 32 + 16), List.filled(8, 0));
      expect(body.sublist(32 + 16, 32 + 24), List.filled(8, 0xff));
    });

    test('request body layout: header count, records, bitmaps', () {
      final body = buildEpgGetBody(const [
        EpgServiceRef(0x1111, 0x2222, 0x3333),
        EpgServiceRef(0x4444, 0x5555, 0x6666),
      ]);
      expect(body.length, 8 + 24 * 2);
      expect(body.sublist(0, 8), [0, 0, 0, 0, 0, 2, 0, 0]);
      expect(body.sublist(8, 16),
          [0x11, 0x11, 0x22, 0x22, 0x33, 0x33, 0, 0]);
      expect(body.sublist(16, 32), List.filled(16, 0xff));
      expect(body.sublist(32, 40),
          [0x44, 0x44, 0x55, 0x55, 0x66, 0x66, 0, 0]);
    });

    test('bitmap sides and the linked-description flag are separate',
        () {
      const services = [EpgServiceRef(0x1111, 0x2222, 0x3333)];
      final basicOnly = buildEpgGetBody(services, extended: false);
      expect(basicOnly.sublist(16, 24), List.filled(8, 0xff));
      expect(basicOnly.sublist(24, 32), List.filled(8, 0));
      final extOnly = buildEpgGetBody(services, basic: false);
      expect(extOnly.sublist(16, 24), List.filled(8, 0));
      expect(extOnly.sublist(24, 32), List.filled(8, 0xff));
      final withLdt =
          buildEpgGetBody(services, includeLinkedDescriptions: true);
      expect(withLdt[8 + 6], 1);
      expect(buildEpgGetBody(services)[8 + 6], 0);
    });

    test('record count is a u16 BE in the header', () {
      final many = List.generate(300, (i) => EpgServiceRef(1, 2, i));
      final body = buildEpgGetBody(many);
      expect(body.sublist(4, 6), [0x01, 0x2c]);
      expect(body.length, 8 + 24 * 300);
    });
  });

  group('EPG acquisition (service boundary)', () {
    test('verinfo -> EPGGet request -> parsed guide; logos parsed',
        () async {
      final versionTable = versionTableOf(const [
        EpgServiceRef(0x1111, 0x2222, 0x3333),
      ]);
      late http.Request epgRequest;
      final client = MockClient((request) async {
        if (request.url.path == '/status/EPGVersionInfoGet') {
          return http.Response.bytes(versionTable, 200);
        }
        if (request.url.path == '/chEpg/EPGGet') {
          epgRequest = request;
          return http.Response.bytes(
              wrapEpgResponse(syntheticPlaintext()), 200);
        }
        if (request.url.path == '/chEpg/channelLogoDataGet') {
          return http.Response.bytes(syntheticLogoFile(), 200);
        }
        return http.Response('', 404);
      });
      final plain = WebApiTransport('192.0.2.1', client: client);
      final authed = WebApiTransport(
        '192.0.2.1',
        client: client,
        tokenProvider: const TokenProvider('58daf0'),
      );
      final service = WebApiEpgService(plain: plain, authed: authed);

      final guide = await service.getProgrammeGuide(2, const [_channel]);
      expect(guide.eventCount, 2);

      // The plan-24 request format: an 8-byte header (record
      // count u16 BE) and one 24-byte record for the version
      // table's service, both segment bitmaps all set;
      // application/binary, token over the raw body.
      expect(epgRequest.method, 'POST');
      expect(epgRequest.headers['content-type'], 'application/binary');
      expect(epgRequest.bodyBytes, [
        0, 0, 0, 0, 0, 1, 0, 0,
        0x11, 0x11, 0x22, 0x22, 0x33, 0x33, 0, 0,
        ...List.filled(16, 0xff),
      ]);
      expect(
        epgRequest.headers['x-dtvtoken'],
        TokenProvider.computeTokenBytes(
            '58daf0', '/chEpg/EPGGet', epgRequest.bodyBytes),
      );

      final logos = await service.getChannelLogos(2);
      expect(logos.keys, [0x3333]);
    });
  });

  group('programme guide screen', () {
    testWidgets('renders the channel column and event titles',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: now,
                duration: const Duration(minutes: 30),
                title: 'テスト番組',
                description: '説明テキスト',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('テスト局'), findsOneWidget);
      expect(find.text('テスト番組'), findsOneWidget);
      expect(find.textContaining('今日'), findsOneWidget);
    });

    testWidgets('a short (5 min) event still renders its title',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: now.subtract(const Duration(minutes: 10)),
                duration: const Duration(minutes: 30),
                title: '長い番組',
              ),
              EpgEvent(
                eventId: 2,
                start: now,
                duration: const Duration(minutes: 5),
                title: '短い番組',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The 5-minute tile is 11px tall: previously the title was
      // only rendered for tiles of 26px or more (plan 22).
      expect(find.text('短い番組'), findsOneWidget);
      expect(find.text('長い番組'), findsOneWidget);
    });

    testWidgets('horizontal scrolling settles on a column boundary',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      Channel channelN(int n) => Channel(
            broadcastingType: 2,
            networkId: 0x1111,
            transportStreamId: 0x2222 + n,
            serviceId: 0x3300 + n,
            serviceType: 1,
            channelNumber: n + 1,
            serviceName: '局$n',
          );
      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          for (var i = 0; i < 6; i++)
            EpgServiceGuide(
              channel: channelN(i),
              events: [
                EpgEvent(
                  eventId: 1,
                  start: now.subtract(const Duration(minutes: 10)),
                  duration: const Duration(minutes: 30),
                  title: '番組$i',
                ),
              ],
            ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final scv = find.byWidgetPredicate((w) =>
          w is SingleChildScrollView &&
          w.scrollDirection == Axis.horizontal);
      expect(scv, findsOneWidget);
      await tester.timedDrag(
          scv, const Offset(-260, 0), const Duration(milliseconds: 500));
      // Let the snap spring run to rest (bounded pumps instead of
      // pumpAndSettle, whose fake-time timeout interacts badly
      // with the timed drag's clock).
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final scrollable = tester.state<ScrollableState>(find.descendant(
          of: scv,
          matching: find.byWidgetPredicate((w) =>
              w is Scrollable && w.axisDirection == AxisDirection.right)));
      // The grid must come to rest exactly on a column boundary,
      // never mid-column (plan 22): the scroll moved, and the
      // settled offset is a whole number of columns. At this
      // narrow width a column is a third of the grid (390 less
      // the ruler and its divider), per epg_layout_policy.
      final pixels = scrollable.position.pixels;
      expect(pixels, greaterThan(0));
      const columnWidth = 349 / 3;
      expect(
        pixels % columnWidth,
        anyOf(closeTo(0, 1.0), closeTo(columnWidth, 1.0)),
      );
      // And the position must go idle: a snap simulation that is
      // re-created on completion loops forever and blocks all
      // further pointer input to the grid (plan 23).
      expect(scrollable.position.activity, isA<IdleScrollActivity>());
    });

    testWidgets('mouse drag scrolls the grid vertically', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      // A guide holding only tomorrow's programmes: the screen
      // opens on that day and the initial jump-to-now (which runs
      // for today only) stays out of the way, so the grid starts
      // at offset 0 whatever time of day the test runs at.
      final tomorrow = DateTime.now().toUtc().add(const Duration(days: 1));
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: tomorrow,
                duration: const Duration(minutes: 30),
                title: '明日の番組',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final grid = find.byWidgetPredicate((w) =>
          w is SingleChildScrollView &&
          w.scrollDirection == Axis.vertical &&
          w.physics is! NeverScrollableScrollPhysics);
      expect(grid, findsOneWidget);
      final scrollable = tester.state<ScrollableState>(find.descendant(
          of: grid,
          matching: find.byWidgetPredicate((w) =>
              w is Scrollable && w.axisDirection == AxisDirection.down)));
      expect(scrollable.position.pixels, 0);

      // Grab the grid with the mouse and pull it upwards: the
      // guide must follow, like it follows a touch swipe.
      final gesture = await tester.startGesture(
        tester.getCenter(grid),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, -300));
      await tester.pump();
      await gesture.up();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scrollable.position.pixels, greaterThan(100));
    });

    testWidgets(
        'mouse drag scrolls the grid horizontally and settles on a '
        'column boundary', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      Channel channelN(int n) => Channel(
            broadcastingType: 2,
            networkId: 0x1111,
            transportStreamId: 0x2222 + n,
            serviceId: 0x3300 + n,
            serviceType: 1,
            channelNumber: n + 1,
            serviceName: '局$n',
          );
      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          for (var i = 0; i < 6; i++)
            EpgServiceGuide(
              channel: channelN(i),
              events: [
                EpgEvent(
                  eventId: 1,
                  start: now.subtract(const Duration(minutes: 10)),
                  duration: const Duration(minutes: 30),
                  title: '番組$i',
                ),
              ],
            ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final scv = find.byWidgetPredicate((w) =>
          w is SingleChildScrollView &&
          w.scrollDirection == Axis.horizontal);
      expect(scv, findsOneWidget);
      // Grab the grid with the mouse and pull it sideways.
      final gesture = await tester.startGesture(
        tester.getCenter(scv),
        kind: PointerDeviceKind.mouse,
      );
      // A real drag arrives as a stream of small moves. The
      // first segment is spent winning the gesture arena from
      // the grid's vertical drag recogniser, so step the pull
      // instead of moving once.
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(const Offset(-65, 0));
        await tester.pump();
      }
      await gesture.up();
      // Let the snap spring run to rest (bounded pumps, as in the
      // touch version of this test above).
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final scrollable = tester.state<ScrollableState>(find.descendant(
          of: scv,
          matching: find.byWidgetPredicate((w) =>
              w is Scrollable && w.axisDirection == AxisDirection.right)));
      final pixels = scrollable.position.pixels;
      expect(pixels, greaterThan(0));
      // A whole number of columns, at this narrow width a
      // third of the grid each (see the touch version above).
      const columnWidth = 349 / 3;
      expect(
        pixels % columnWidth,
        anyOf(closeTo(0, 1.0), closeTo(columnWidth, 1.0)),
      );
      expect(scrollable.position.activity, isA<IdleScrollActivity>());
    });

    testWidgets('diagonal drags scroll the grid on both axes at once',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      Channel channelN(int n) => Channel(
            broadcastingType: 2,
            networkId: 0x1111,
            transportStreamId: 0x2222 + n,
            serviceId: 0x3300 + n,
            serviceType: 1,
            channelNumber: n + 1,
            serviceName: '局$n',
          );
      // A guide holding only tomorrow's programmes (JST), so the
      // initial jump-to-now stays out of the way and the grid
      // starts at offset 0 on both axes.
      final jstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
      final firstDay = DateTime.utc(jstNow.year, jstNow.month, jstNow.day)
          .add(const Duration(days: 1))
          .subtract(const Duration(hours: 9));
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          for (var s = 0; s < 8; s++)
            EpgServiceGuide(
              channel: channelN(s),
              events: [
                for (var i = 0; i < 48; i++)
                  EpgEvent(
                    eventId: i + 1,
                    start: firstDay.add(Duration(minutes: 30 * i)),
                    duration: const Duration(minutes: 30),
                    title: '番組$s-$i',
                  ),
              ],
            ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final scv = find.byWidgetPredicate((w) =>
          w is SingleChildScrollView &&
          w.scrollDirection == Axis.horizontal);
      expect(scv, findsOneWidget);
      ScrollPosition positionOf(AxisDirection axis) => tester
          .stateList<ScrollableState>(
              find.descendant(of: scv, matching: find.byType(Scrollable)))
          .map((s) => s.position)
          .firstWhere((p) => p.axisDirection == axis);
      final hPos = positionOf(AxisDirection.right);
      final vPos = positionOf(AxisDirection.down);
      expect(hPos.pixels, 0);
      expect(vPos.pixels, 0);

      // Phase 1 (mouse): pull the grid diagonally. With the two
      // scroll views' own drag recognisers, the gesture arena
      // locked the drag to whichever axis crossed the slop
      // first; through the grid's single pan recogniser both
      // axes must follow the same drag.
      final mouse = await tester.startGesture(
        tester.getCenter(scv),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 6; i++) {
        await mouse.moveBy(const Offset(-40, -40));
        await tester.pump();
      }
      expect(hPos.pixels, greaterThan(100));
      expect(vPos.pixels, greaterThan(100));
      await mouse.up();
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // The channel axis still settles on a column boundary and
      // both positions come fully to rest.
      expect(hPos.pixels % 172, anyOf(closeTo(0, 1.0), closeTo(172, 1.0)));
      expect(hPos.activity, isA<IdleScrollActivity>());
      expect(vPos.activity, isA<IdleScrollActivity>());

      // Phase 2 (touch): drag back diagonally; both axes must
      // follow again, by roughly the dragged amount.
      final hBefore = hPos.pixels;
      final vBefore = vPos.pixels;
      final touch = await tester.startGesture(tester.getCenter(scv));
      for (var i = 0; i < 3; i++) {
        await touch.moveBy(const Offset(40, 40));
        await tester.pump();
      }
      expect(hPos.pixels, lessThan(hBefore - 40));
      expect(vPos.pixels, lessThan(vBefore - 40));
      await touch.up();
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(hPos.pixels % 172, anyOf(closeTo(0, 1.0), closeTo(172, 1.0)));
      expect(hPos.activity, isA<IdleScrollActivity>());
      expect(vPos.activity, isA<IdleScrollActivity>());
    });

    testWidgets('mouse click on an event tile still opens the detail',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: now.subtract(const Duration(minutes: 30)),
                duration: const Duration(minutes: 60),
                title: 'テスト番組',
                description: '説明テキスト',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // A plain mouse click (no drag) must still select the
      // programme: enabling mouse drags must not eat tile taps.
      await tester.tap(find.text('テスト番組'),
          kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(EpgEventDetailDialog), findsOneWidget);
    });

    testWidgets(
        'after a horizontal scroll the grid still scrolls vertically '
        'and tiles still respond (plan 23)', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      Channel channelN(int n) => Channel(
            broadcastingType: 2,
            networkId: 0x1111,
            transportStreamId: 0x2222 + n,
            serviceId: 0x3300 + n,
            serviceType: 1,
            channelNumber: n + 1,
            serviceName: '局$n',
          );
      // Two full days starting tomorrow (JST), so the initial
      // jump-to-now never interferes at any time of day.
      final jstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
      final firstDay = DateTime.utc(jstNow.year, jstNow.month, jstNow.day)
          .add(const Duration(days: 1))
          .subtract(const Duration(hours: 9));
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          for (var s = 0; s < 6; s++)
            EpgServiceGuide(
              channel: channelN(s),
              events: [
                for (var d = 0; d < 2; d++)
                  for (var i = 0; i < 48; i++)
                    EpgEvent(
                      eventId: d * 100 + i + 1,
                      start: firstDay
                          .add(Duration(days: d, minutes: 30 * i)),
                      duration: const Duration(minutes: 30),
                      title: '番組$s-$d-$i',
                    ),
              ],
            ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider
                .overrideWithValue(InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final hScv = find.byWidgetPredicate((w) =>
          w is SingleChildScrollView &&
          w.scrollDirection == Axis.horizontal);
      expect(hScv, findsOneWidget);
      ScrollPosition positionOf(AxisDirection axis) => tester
          .stateList<ScrollableState>(
              find.descendant(of: hScv, matching: find.byType(Scrollable)))
          .map((s) => s.position)
          .firstWhere((p) => p.axisDirection == axis);
      final hPos = positionOf(AxisDirection.right);
      final vPos = positionOf(AxisDirection.down);

      // 1) Scroll sideways, like reaching for a later channel.
      await tester.timedDragFrom(const Offset(215, 500),
          const Offset(-260, 0), const Duration(milliseconds: 400));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(hPos.pixels, greaterThan(0));
      // A whole number of columns, at this width (430 less the
      // ruler and its divider) a third of the grid each, per
      // epg_layout_policy.
      const columnWidth = 389 / 3;
      expect(
        hPos.pixels % columnWidth,
        anyOf(closeTo(0, 1.0), closeTo(columnWidth, 1.0)),
      );
      // The snap must come fully to rest (plan 23: a snap physics
      // that keeps re-creating its ballistic simulation leaves the
      // position scrolling forever and the grid stops accepting
      // drags and taps).
      expect(hPos.activity, isA<IdleScrollActivity>());

      // 2) Tiles still respond to taps (event detail dialog),
      // checked while the grid is at a known offset (v = 0, so
      // (215, 500) lands mid-tile).
      await tester.tapAt(const Offset(215, 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('閉じる'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AlertDialog), findsNothing);

      // 3) Vertical drags move the grid again.
      final before = vPos.pixels;
      await tester.timedDragFrom(const Offset(215, 500),
          const Offset(0, -400), const Duration(milliseconds: 400));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(vPos.pixels, greaterThan(before + 100));

      // 4) Switching days keeps vertical scrolling alive.
      await tester.tap(find.byType(ChoiceChip).at(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final beforeSwitch = vPos.pixels;
      await tester.timedDragFrom(const Offset(215, 500),
          const Offset(0, -400), const Duration(milliseconds: 400));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(vPos.pixels, greaterThan(beforeSwitch + 100));
    });

    testWidgets('initial jump-to-now stays inside the scroll range',
        (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      final jstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
      final todayStart =
          DateTime.utc(jstNow.year, jstNow.month, jstNow.day)
              .subtract(const Duration(hours: 9));
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: const Channel(
              broadcastingType: 2,
              networkId: 0x1111,
              transportStreamId: 0x2222,
              serviceId: 0x3300,
              serviceType: 1,
              channelNumber: 1,
              serviceName: '局0',
            ),
            events: [
              for (var i = 0; i < 48; i++)
                EpgEvent(
                  eventId: i + 1,
                  start: todayStart.add(Duration(minutes: 30 * i)),
                  duration: const Duration(minutes: 30),
                  title: '番組$i',
                ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider
                .overrideWithValue(InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final gridScv = find.descendant(
        of: find.byWidgetPredicate((w) =>
            w is SingleChildScrollView &&
            w.scrollDirection == Axis.horizontal),
        matching: find.byWidgetPredicate((w) =>
            w is SingleChildScrollView &&
            w.scrollDirection == Axis.vertical),
      );
      final pos = tester
          .state<ScrollableState>(
              find.descendant(of: gridScv, matching: find.byType(Scrollable)))
          .position;
      // Late in the evening the raw (now - 1h) target passes the
      // end of the day grid; the jump must be clamped (plan 23).
      expect(pos.pixels, lessThanOrEqualTo(pos.maxScrollExtent + 0.5));
    });
  });

  group('hidden genres in the guide grid (plan 95)', () {
    Future<void> pumpGuide(
      WidgetTester tester, {
      InMemoryKeyValueStore? keyValues,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const reg = RegisteredNasne(
        host: '192.0.2.1',
        udn: 'uuid:test',
        friendlyName: 'nasne',
        macAddr: '00:11:22:33:44:55',
      );
      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: now,
                duration: const Duration(minutes: 30),
                title: 'ニュース番組',
                genreLevel1: 0,
              ),
              EpgEvent(
                eventId: 2,
                start: now.add(const Duration(minutes: 30)),
                duration: const Duration(minutes: 30),
                title: 'ドラマ番組',
                genreLevel1: 3,
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
                InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
            keyValueStoreProvider
                .overrideWithValue(keyValues ?? InMemoryKeyValueStore()),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
    }

    testWidgets('a hidden genre paints blank, the others stay', (
      tester,
    ) async {
      final keyValues = InMemoryKeyValueStore();
      await keyValues.write('epg_hidden_genres', '3');
      await pumpGuide(tester, keyValues: keyValues);
      expect(find.text('ニュース番組'), findsOneWidget);
      expect(find.text('ドラマ番組'), findsNothing);
    });

    testWidgets('without the setting both genres show', (tester) async {
      await pumpGuide(tester);
      expect(find.text('ニュース番組'), findsOneWidget);
      expect(find.text('ドラマ番組'), findsOneWidget);
    });
  });

  group('watch from the guide (plan 95)', () {
    const reg = RegisteredNasne(
      host: '192.0.2.1',
      udn: 'uuid:test',
      friendlyName: 'nasne',
      macAddr: '00:11:22:33:44:55',
    );

    test('liveChannelForService matches the identity triple', () {
      const channel = LiveChannel(
        id: '0/video/LiveTuner/DTTB/ch?nid=1111&tsid=2222&svid=3333',
        bandId: '0/video/LiveTuner/DTTB',
        networkId: 0x1111,
        transportStreamId: 0x2222,
        serviceId: 0x3333,
        programTitle: 'ライブ番組',
      );
      const bands = [
        LiveBand(
          containerId: '0/video/LiveTuner/DTTB',
          title: '地上デジタル',
          channels: [channel],
        ),
      ];
      expect(
        liveChannelForService(
          bands,
          networkId: 0x1111,
          transportStreamId: 0x2222,
          serviceId: 0x3333,
        ),
        channel,
      );
      expect(
        liveChannelForService(
          bands,
          networkId: 0x1111,
          transportStreamId: 0x2222,
          serviceId: 0x4444,
        ),
        isNull,
      );
      expect(
        liveChannelForService(
          const [],
          networkId: 0x1111,
          transportStreamId: 0x2222,
          serviceId: 0x3333,
        ),
        isNull,
      );
    });

    Future<void> pumpDetailDialog(
      WidgetTester tester,
      EpgEvent event,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showEpgEventDetail(
                  context,
                  reg: reg,
                  channel: _channel,
                  channelName: 'テスト局',
                  event: event,
                  onWatch: () {},
                ),
                child: const Text('開く'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('開く'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('the watch action shows only while on air', (tester) async {
      final now = DateTime.now().toUtc();
      await pumpDetailDialog(
        tester,
        EpgEvent(
          eventId: 1,
          start: now.subtract(const Duration(minutes: 10)),
          duration: const Duration(minutes: 60),
          title: '放送中の番組',
        ),
      );
      expect(find.text('試聴'), findsOneWidget);
      expect(find.text('録画予約'), findsOneWidget);
    });

    testWidgets('a future event offers a reservation, not watching', (
      tester,
    ) async {
      final now = DateTime.now().toUtc();
      await pumpDetailDialog(
        tester,
        EpgEvent(
          eventId: 2,
          start: now.add(const Duration(hours: 2)),
          duration: const Duration(minutes: 30),
          title: '未来の番組',
        ),
      );
      expect(find.text('試聴'), findsNothing);
      expect(find.text('録画予約'), findsOneWidget);
    });

    testWidgets('an ended event offers neither action', (tester) async {
      final now = DateTime.now().toUtc();
      await pumpDetailDialog(
        tester,
        EpgEvent(
          eventId: 3,
          start: now.subtract(const Duration(hours: 2)),
          duration: const Duration(minutes: 30),
          title: '終わった番組',
        ),
      );
      expect(find.text('試聴'), findsNothing);
      expect(find.text('録画予約'), findsNothing);
      expect(find.text('閉じる'), findsOneWidget);
    });

    testWidgets('an on-air tile leads to the live detail page', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: now.subtract(const Duration(minutes: 10)),
                duration: const Duration(minutes: 60),
                title: '放送中の番組',
              ),
            ],
          ),
        ],
      );
      const liveBands = [
        LiveBand(
          containerId: '0/video/LiveTuner/DTTB',
          title: '地上デジタル',
          channels: [
            LiveChannel(
              id: '0/video/LiveTuner/DTTB/ch?nid=1111&tsid=2222&svid=3333',
              bandId: '0/video/LiveTuner/DTTB',
              networkId: 0x1111,
              transportStreamId: 0x2222,
              serviceId: 0x3333,
              channelName: 'テスト局',
              programTitle: 'ライブ番組',
            ),
          ],
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider
                .overrideWithValue(InMemoryRegistrationStore(const [reg])),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider
                .overrideWith((ref, r) async => const <int, List<int>>{}),
            liveChannelsProvider.overrideWith((ref, r) async => liveBands),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('放送中の番組'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('試聴'), findsOneWidget);

      await tester.tap(find.text('試聴'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      // The live detail page for the guide's channel.
      expect(find.text('ライブ番組'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '視聴'), findsOneWidget);
    });
  });

  group('guide tile menu (owner request 2026-11-27)', () {
    const reg = RegisteredNasne(
      host: '192.0.2.1',
      udn: 'uuid:test',
      friendlyName: 'nasne',
      macAddr: '00:11:22:33:44:55',
    );

    EpgGuide tileGuide(EpgEvent event) => EpgGuide(
      broadcastingType: 2,
      services: [
        EpgServiceGuide(channel: _channel, events: [event]),
      ],
    );

    Widget tileHost(
      _TileMenuFakeSchedules schedules,
      EpgGuide guide, {
      List<LiveBand>? liveBands,
      InMemoryKeyValueStore? keyValues,
    }) {
      final bundle = DeviceServices(
        deviceInfo: _TileMenuStubDeviceInfo(),
        settings: _TileMenuStubSettings(),
        schedules: schedules,
        titles: _TileMenuStubTitles(),
        metadata: _TileMenuStubMetadata(),
        live: _TileMenuStubLive(),
        playback: const UnsupportedPlaybackEngine(),
      );
      return ProviderScope(
        overrides: [
          registrationStoreProvider.overrideWithValue(
            InMemoryRegistrationStore(const [reg]),
          ),
          keyValueStoreProvider.overrideWithValue(
            keyValues ?? InMemoryKeyValueStore(),
          ),
          epgGuideProvider.overrideWith((ref, r) async => guide),
          channelLogosProvider.overrideWith(
            (ref, r) async => const <int, List<int>>{},
          ),
          deviceServicesProvider.overrideWith((ref, r) => bundle),
          if (liveBands != null)
            liveChannelsProvider.overrideWith((ref, r) async => liveBands),
        ],
        child: const MaterialApp(home: EpgScreen()),
      );
    }

    Future<void> pumpGuide(WidgetTester tester, Widget host) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('a long press on a tile opens its menu, and 録画 '
        'reserves the programme through the shared create', (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().add(const Duration(minutes: 30));
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 30),
              title: 'これからの番組',
            ),
          ),
        ),
      );
      expect(find.text('これからの番組'), findsOneWidget);

      await tester.longPress(find.text('これからの番組'));
      await tester.pumpAndSettle();

      // The menu alone: the hold neither opened the detail
      // dialog (its tap is swallowed) nor reserved yet.
      expect(find.text('録画'), findsOneWidget);
      expect(find.text('録画予約'), findsNothing);
      expect(schedules.created, isEmpty);

      await tester.tap(find.text('録画'));
      await tester.pumpAndSettle();

      // The repeat sheet stands between the menu and the
      // create (owner request 2026-11-29): nothing is
      // reserved until a choice is made.
      expect(find.text('一回録画'), findsOneWidget);
      expect(schedules.created, isEmpty);

      await tester.tap(find.text('一回録画'));
      await tester.pumpAndSettle();

      // The candidate the guide's own creation path builds:
      // the event's start, length and id, on its channel.
      expect(schedules.created, hasLength(1));
      final created = schedules.created.single;
      expect(created.eventId, 1);
      expect(created.channel.serviceId, 0x3333);
      expect(created.durationSeconds, 30 * 60);
      expect(find.text('予約を作成しました'), findsOneWidget);
    });

    testWidgets('a right click on a tile opens its menu', (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().add(const Duration(minutes: 30));
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 30),
              title: 'これからの番組',
            ),
          ),
        ),
      );

      final tile = find.text('これからの番組');
      final gesture = await tester.startGesture(
        tester.getCenter(tile),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('録画'), findsOneWidget);
      // A right click is not a tap: no detail dialog.
      expect(find.text('録画予約'), findsNothing);

      await tester.tap(find.text('録画'));
      await tester.pumpAndSettle();
      // The repeat sheet, as on the long-press path.
      await tester.tap(find.text('一回録画'));
      await tester.pumpAndSettle();
      expect(schedules.created, hasLength(1));
      expect(find.text('予約を作成しました'), findsOneWidget);
    });

    testWidgets(
        'the menu of an on-air programme offers watching, and '
        '視聴する opens the live detail page', (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().subtract(const Duration(minutes: 10));
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 60),
              title: '放送中の番組',
            ),
          ),
          liveBands: const [
            LiveBand(
              containerId: '0/video/LiveTuner/DTTB',
              title: '地上デジタル',
              channels: [
                LiveChannel(
                  id: '0/video/LiveTuner/DTTB/ch?nid=1111&tsid=2222&svid=3333',
                  bandId: '0/video/LiveTuner/DTTB',
                  networkId: 0x1111,
                  transportStreamId: 0x2222,
                  serviceId: 0x3333,
                  channelName: 'テスト局',
                  programTitle: 'ライブ番組',
                ),
              ],
            ),
          ],
        ),
      );
      expect(find.text('放送中の番組'), findsOneWidget);

      await tester.longPress(find.text('放送中の番組'));
      await tester.pumpAndSettle();

      // The official app's shape: info, watch (on air only),
      // record — and no un-record for an unreserved programme.
      expect(find.text('番組情報を見る'), findsOneWidget);
      expect(find.text('視聴する'), findsOneWidget);
      expect(find.text('録画'), findsOneWidget);
      expect(find.text('録画解除'), findsNothing);

      await tester.tap(find.text('視聴する'));
      await tester.pumpAndSettle();

      // The live detail page for the guide's channel.
      expect(find.text('ライブ番組'), findsOneWidget);
    });

    testWidgets('番組情報を見る in the menu opens the detail dialog',
        (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().add(const Duration(minutes: 30));
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 30),
              title: 'これからの番組',
            ),
          ),
        ),
      );

      await tester.longPress(find.text('これからの番組'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('番組情報を見る'));
      await tester.pumpAndSettle();

      // The same dialog a plain tap opens: its reservation
      // action is there, and the menu is gone.
      expect(find.text('録画予約'), findsOneWidget);
      expect(find.text('番組情報を見る'), findsNothing);
      expect(schedules.created, isEmpty);
    });

    testWidgets(
        'a reserved programme offers 録画解除 in place of 録画, and '
        'deleting runs the one confirmation before the device call',
        (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().add(const Duration(minutes: 30));
      schedules.items.add(
        RecordSchedule(
          id: '700',
          start: start,
          durationSeconds: 30 * 60,
          conditionId: '1',
          channel: const ScheduleChannel(
            broadcastingType: 2,
            channelType: 2,
            serviceId: 0x3333,
          ),
          desiredQualityMode: 100,
          desiredMatchingId: '0x1111,0x2222,0x3333,0x0001',
          reservationCreatorId: '2000',
          priorityFlag: 0,
          recordDestinationId: 'HDD',
        ),
      );
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 30),
              title: '予約済みの番組',
            ),
          ),
        ),
      );
      expect(find.text('予約済みの番組'), findsOneWidget);

      await tester.longPress(find.text('予約済みの番組'));
      await tester.pumpAndSettle();

      expect(find.text('録画解除'), findsOneWidget);
      expect(find.text('録画'), findsNothing);

      await tester.tap(find.text('録画解除'));
      await tester.pumpAndSettle();

      // The detail dialog's own confirmation stands between
      // the menu and the device: nothing is deleted yet.
      expect(find.text('予約を削除'), findsOneWidget);
      expect(schedules.deleted, isEmpty);

      await tester.tap(find.text('削除'));
      await tester.pumpAndSettle();

      expect(schedules.deleted, ['700']);
      expect(find.text('予約を削除しました'), findsOneWidget);
    });

    testWidgets('a pinch on the grid zooms the day density in',
        (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().add(const Duration(minutes: 30));
      // A stored scale pins the density this test measures:
      // an untouched guide on this narrow surface opens at
      // its viewport's default (some 15 hours framed), not
      // at the base density.
      final keyValues = InMemoryKeyValueStore();
      await keyValues.write('epg_zoom_scale', '1.0');
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 30),
              title: 'これからの番組',
            ),
          ),
          keyValues: keyValues,
        ),
      );
      final tile = find.ancestor(
        of: find.text('これからの番組'),
        matching: find.byType(InkWell),
      );
      expect(tile, findsOneWidget);
      // 30 minutes at the base density (2.4 px/min), minus
      // the tile's 1px gap.
      expect(tester.getSize(tile).height, closeTo(71, 0.6));

      final center = tester.getCenter(tile);
      final first = await tester.startGesture(center + const Offset(0, -20));
      final second = await tester.startGesture(center + const Offset(0, 20));
      await first.moveBy(const Offset(0, -20));
      await second.moveBy(const Offset(0, 20));
      await tester.pumpAndSettle();
      await first.up();
      await second.up();
      await tester.pumpAndSettle();

      // The fingers doubled their distance: the tile is
      // twice as tall (30 minutes at 4.8 px/min).
      expect(tester.getSize(tile).height, closeTo(143, 1.5));
    });

    testWidgets('an untouched guide on this phone frames some '
        'fifteen hours', (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().add(const Duration(minutes: 30));
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 60),
              title: '一時間の番組',
            ),
          ),
        ),
      );
      final tile = find.ancestor(
        of: find.text('一時間の番組'),
        matching: find.byType(InkWell),
      );
      expect(tile, findsOneWidget);
      // At the classic base density an hour stands 143px
      // tall and the grid shows some four and a half hours;
      // the viewport default (epg_zoom_policy.dart) frames
      // 900 minutes in the grid's height, so the hour tile
      // stands near 44px here.
      expect(tester.getSize(tile).height, inInclusiveRange(36, 54));
    });

    testWidgets('録画 from the menu offers repeats, and 毎週 '
        'registers an auto record rule', (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final keyValues = InMemoryKeyValueStore();
      final start = DateTime.now().add(const Duration(days: 2));
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 30),
              title: 'これからの番組',
            ),
          ),
          keyValues: keyValues,
        ),
      );

      await tester.longPress(find.text('これからの番組'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('録画'));
      await tester.pumpAndSettle();

      // The sheet names the mechanism on its face and
      // offers the official app's repeats.
      expect(
        find.text('繰り返しは「おまかせ録画」のルールとして登録されます'),
        findsOneWidget,
      );
      expect(find.text('毎日'), findsOneWidget);
      expect(find.text('月〜土'), findsOneWidget);
      expect(find.text('月〜金'), findsOneWidget);
      expect(schedules.created, isEmpty);

      await tester.tap(find.textContaining('毎週'));
      await tester.pumpAndSettle();

      // The rule landed in the rule store: the programme's
      // title as its keyword, on its channel, on its own
      // JST weekday, enabled.
      final rules = decodeAutoRecordRules(
        await keyValues.read('auto_record_rules'),
      );
      expect(rules, hasLength(1));
      expect(rules.single.keyword, 'これからの番組');
      expect(rules.single.channel?.serviceId, 0x3333);
      expect(rules.single.weekdays, {jstWallClock(start).weekday});
      expect(rules.single.enabled, isTrue);
      // And the confirmation names the mechanism.
      expect(
        find.textContaining('おまかせ録画ルールとして登録しました（毎週'),
        findsOneWidget,
      );
    });

    testWidgets('the grid scrolls continuously across midnight '
        'into the next day, and the day chip follows', (tester) async {
      final schedules = _TileMenuFakeSchedules();
      // Two future days (JST dates as UTC-midnight dates,
      // the screen's convention), clear of today so the
      // grid opens at the span's start.
      final nowJst = jstWallClock(DateTime.now());
      final day1 = DateTime.utc(
        nowJst.year,
        nowJst.month,
        nowJst.day,
      ).add(const Duration(days: 3));
      final day2 = day1.add(const Duration(days: 1));
      DateTime at(DateTime day, int hour, int minute) =>
          day.add(Duration(hours: hour - 9, minutes: minute));
      String chipLabel(DateTime day) =>
          '${day.month}/${day.day} '
          '(${formatWeekdayJst(day.add(const Duration(hours: 9)))})';
      Finder chip(DateTime day) => find.widgetWithText(ChoiceChip, chipLabel(day));
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: at(day1, 23, 0),
                duration: const Duration(minutes: 30),
                title: '初日の番組',
              ),
              EpgEvent(
                eventId: 2,
                start: at(day2, 3, 0),
                duration: const Duration(minutes: 30),
                title: '翌日の番組',
              ),
            ],
          ),
        ],
      );
      await pumpGuide(tester, tileHost(schedules, guide));

      // The first day is the selected one, and the next
      // day's programme sits far below the fold.
      expect(tester.widget<ChoiceChip>(chip(day1)).selected, isTrue);
      expect(tester.widget<ChoiceChip>(chip(day2)).selected, isFalse);
      final nextDayTile = find.text('翌日の番組');
      expect(nextDayTile, findsOneWidget);
      expect(tester.getCenter(nextDayTile).dy, greaterThan(844));

      // Scroll down in steps, across the midnight
      // boundary, until the next day's programme nears
      // the top of the grid — the viewport's top is then
      // inside the next day, hours past the boundary the
      // scroll crossed without any day switch.
      for (var i = 0; i < 20; i++) {
        if (tester.getCenter(nextDayTile).dy <= 300) break;
        await tester.timedDragFrom(
          const Offset(200, 600),
          const Offset(0, -100),
          const Duration(milliseconds: 300),
        );
        await tester.pumpAndSettle();
      }
      expect(tester.getCenter(nextDayTile).dy, inInclusiveRange(140, 330));
      // The selector's highlight followed the scroll into
      // the next day.
      expect(tester.widget<ChoiceChip>(chip(day2)).selected, isTrue);
      expect(tester.widget<ChoiceChip>(chip(day1)).selected, isFalse);
    });

    testWidgets('tapping a day chip jumps the continuous grid '
        'to that day', (tester) async {
      final schedules = _TileMenuFakeSchedules();
      final nowJst = jstWallClock(DateTime.now());
      final day1 = DateTime.utc(
        nowJst.year,
        nowJst.month,
        nowJst.day,
      ).add(const Duration(days: 3));
      final day2 = day1.add(const Duration(days: 1));
      DateTime at(DateTime day, int hour, int minute) =>
          day.add(Duration(hours: hour - 9, minutes: minute));
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: _channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: at(day1, 23, 0),
                duration: const Duration(minutes: 30),
                title: '初日の番組',
              ),
              EpgEvent(
                eventId: 2,
                start: at(day2, 0, 30),
                duration: const Duration(minutes: 30),
                title: '翌日の番組',
              ),
            ],
          ),
        ],
      );
      await pumpGuide(tester, tileHost(schedules, guide));
      final nextDayTile = find.text('翌日の番組');
      expect(tester.getCenter(nextDayTile).dy, greaterThan(844));

      await tester.tap(
        find.widgetWithText(
          ChoiceChip,
          '${day2.month}/${day2.day} '
          '(${formatWeekdayJst(day2.add(const Duration(hours: 9)))})',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The grid stands at the picked day: its early
      // programme is on screen with no scrolling at all.
      expect(tester.getCenter(nextDayTile).dy, inInclusiveRange(200, 820));
    });

    testWidgets('a programme that has ended offers no menu; the hold '
        'goes on to the detail, which offers it no reservation', (
      tester,
    ) async {
      final schedules = _TileMenuFakeSchedules();
      final start = DateTime.now().subtract(const Duration(minutes: 30));
      await pumpGuide(
        tester,
        tileHost(
          schedules,
          tileGuide(
            EpgEvent(
              eventId: 1,
              start: start,
              duration: const Duration(minutes: 15),
              title: '終わった番組',
            ),
          ),
        ),
      );
      expect(find.text('終わった番組'), findsOneWidget);

      await tester.longPress(find.text('終わった番組'));
      await tester.pumpAndSettle();

      // No menu item anywhere, and nothing reserved; the
      // hold's tap tail opened the detail dialog, whose
      // only action for an ended programme is closing.
      expect(find.text('録画'), findsNothing);
      expect(find.text('録画予約'), findsNothing);
      expect(find.text('閉じる'), findsOneWidget);
      expect(schedules.created, isEmpty);
      await tester.tap(find.text('閉じる'));
      await tester.pumpAndSettle();
    });
  });
}

/// The schedules service behind the guide tile menu tests:
/// records what the shared create was asked to make, and
/// answers the conflict check with no conflicts.
class _TileMenuFakeSchedules implements ScheduleService {
  final List<RecordSchedule> items = [];
  final List<NewRecordSchedule> created = [];
  final List<String> deleted = [];

  @override
  Future<List<RecordSchedule>> listSchedules({
    int startingIndex = 0,
    int requestedCount = 50,
  }) async => [...items];

  @override
  Future<String> createSchedule(NewRecordSchedule schedule) async {
    created.add(schedule);
    return '900';
  }

  @override
  Future<void> updateSchedule(ScheduleUpdate update) async {}

  @override
  Future<void> deleteSchedule(String id) async {
    deleted.add(id);
  }

  @override
  Future<List<RecordSchedule>> checkConflicts(
    NewRecordSchedule candidate,
  ) async => const [];
}

/// A service the tile menu never calls; any call is a test
/// bug, so it throws.
class _TileMenuUnused {
  static Never call(Invocation invocation) =>
      throw UnimplementedError('unused fake: $invocation');
}

class _TileMenuStubDeviceInfo implements DeviceInfoService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      _TileMenuUnused.call(invocation);
}

class _TileMenuStubSettings implements SettingsService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      _TileMenuUnused.call(invocation);
}

class _TileMenuStubTitles implements TitleCatalogService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      _TileMenuUnused.call(invocation);
}

class _TileMenuStubMetadata implements MetadataService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      _TileMenuUnused.call(invocation);
}

class _TileMenuStubLive implements LiveCatalogService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      _TileMenuUnused.call(invocation);
}
