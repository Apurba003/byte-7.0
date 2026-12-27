// © 2026 Apurba Laskar
// 5.0.1 DEV fix TEST FAIL 3 stutter path:
// 1 unknown bitrate (null) par downgrade reload allow (label guess nahi).
// 2 catalogue first-play length cache miss par plain URI nahi —
//   _linkAlive Content-Range length, warna bounded probe <=1.5s,
//   fail toh plain. Start lag na badhe.
// 3 streams race-cancel: attempt/probe/sweep se pehle dead check,
//   cancelled generic catch mein retry nahi.
import 'dart:io';
import 'dart:typed_data';

import 'package:byte/core/innertube.dart';
import 'package:byte/core/models.dart';
import 'package:byte/core/net.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/core/web_stream_fallback.dart';
import 'package:byte/player/byte_handler.dart';
import 'package:byte/player/chunked_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart' show UriAudioSource;

import 'helpers.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n'); // Windows CRLF checkout
Item song(String id) => Item(
  kind: ItemKind.song,
  id: id,
  title: 'Song $id',
  artists: const [ArtistRef('A')],
  durationSec: 200,
);

Map<String, dynamic> oneFormatPlayer(String id, int bitrate) => {
  'playabilityStatus': {'status': 'OK'},
  'streamingData': {
    'adaptiveFormats': [
      {
        'itag': 140,
        'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
        'bitrate': bitrate,
        'contentLength': '900000',
        'approxDurationMs': '200000',
        'url': 'https://media.example/$id/$bitrate?expire=4102444800',
      },
    ],
  },
};

void main() {
  group('1 unknown bitrate downgrade', () {
    test('null bitrate cap se upar maana jaye, known ka faisla waisa hi', () {
      // Unknown: har cap par reload worth hai (pehle null->0, kabhi nahi).
      for (final cap in [96000, 160000, 320000]) {
        expect(
          ByteAudioHandler.downgradeWorthReload(bitrate: null, capBitrate: cap),
          isTrue,
          reason: 'unknown bitrate cap $cap par downgrade reload allow ho',
        );
      }
      // Known: cap ke andar/10% slack mein reload nahi, upar hai toh hai.
      expect(
        ByteAudioHandler.downgradeWorthReload(bitrate: 160000, capBitrate: 160000),
        isFalse,
      );
      expect(
        ByteAudioHandler.downgradeWorthReload(bitrate: 176000, capBitrate: 160000),
        isFalse,
        reason: '1.1x slack ke andar bina wajah reload nahi',
      );
      expect(
        ByteAudioHandler.downgradeWorthReload(bitrate: 320000, capBitrate: 160000),
        isTrue,
      );
      expect(
        ByteAudioHandler.downgradeWorthReload(bitrate: 96000, capBitrate: 96000),
        isFalse,
      );
    });

    test('wiring: null ko 0 nahi banaya, label guess bhi nahi', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('final bitrate = currentStream.value?.bitrate;'));
      expect(h, isNot(contains('currentStream.value?.bitrate ?? 0')));
      expect(
        h,
        contains('downgradeWorthReload(bitrate: bitrate, capBitrate: capBitrate)'),
      );
      // Label sach waisa hi: suffix na mile toh bitrate null, badge AAC.
      expect(h, contains('bitrate: suffix == null ? null : int.parse(suffix) * 1000'));
    });
  });

  group('2 catalogue first-play chunked', () {
    test('contentRangeLength parse sach', () {
      expect(WebStreamFallback.contentRangeLength('bytes 0-1023/7777777'), 7777777);
      expect(WebStreamFallback.contentRangeLength('bytes 0-0/123'), 123);
      expect(WebStreamFallback.contentRangeLength('bytes 0-1023/*'), isNull);
      expect(WebStreamFallback.contentRangeLength(null), isNull);
      expect(WebStreamFallback.contentRangeLength(''), isNull);
      expect(WebStreamFallback.contentRangeLength('bytes 0-0/0'), isNull);
    });

    test('_linkAlive Content-Range se length seekhta hai, extra request nahi', () async {
      var rangeProbes = 0;
      final client = MockClient((req) async {
        if (req.url.host.contains('saavncdn')) {
          rangeProbes++;
          expect(req.headers['Range'], 'bytes=0-1023');
          return http.Response(
            'x' * 1024,
            206,
            headers: {'content-range': 'bytes 0-1023/7777777'},
          );
        }
        return http.Response(
          '{"data":{"results":[{"name":"Gehra Hua","primaryArtists":"Arijit Singh",'
          '"duration":"362","downloadUrl":['
          '{"quality":"160kbps","link":"https://aac.saavncdn.com/y_160.mp4"},'
          '{"quality":"320kbps","link":"https://aac.saavncdn.com/y_320.mp4"}]}]}}',
          200,
        );
      });
      final fb = WebStreamFallback(client: client);
      const item = Item(
        kind: ItemKind.song,
        id: 'gehra501c',
        title: 'Gehra Hua',
        artists: [ArtistRef('Arijit Singh', '1')],
        durationSec: 362,
      );
      final url = await fb.urlFor(item, AudioQuality.high);
      expect(url.toString(), 'https://aac.saavncdn.com/y_320.mp4');
      expect(rangeProbes, 1, reason: 'sirf purana _linkAlive probe, naya nahi');
      expect(fb.lengthFor(url!), 7777777);
      // Dusri quality ki length guess nahi: 160 path ki length pata nahi.
      expect(fb.lengthFor(Uri.parse('https://aac.saavncdn.com/y_160.mp4')), isNull);
    });

    test('_linkAlive 200 error page ki length bogus nahi seekhta', () async {
      final client = MockClient((req) async {
        if (req.url.host.contains('saavncdn')) {
          return http.Response('<html>error</html>', 200,
              headers: {'content-type': 'text/html'});
        }
        return http.Response(
          '{"data":{"results":[{"name":"Gehra Hua","primaryArtists":"Arijit Singh",'
          '"duration":"362","downloadUrl":['
          '{"quality":"320kbps","link":"https://aac.saavncdn.com/z_320.mp4"}]}]}}',
          200,
        );
      });
      final fb = WebStreamFallback(client: client);
      const item = Item(
        kind: ItemKind.song,
        id: 'gehra501d',
        title: 'Gehra Hua',
        artists: [ArtistRef('Arijit Singh', '1')],
        durationSec: 362,
      );
      final url = await fb.urlFor(item, AudioQuality.high);
      expect(url, isNotNull);
      expect(fb.lengthFor(url!), isNull,
          reason: 'error page length chunked ko galat length na de');
    });

    group('handler first play', () {
      late ByteAudioHandler p;
      setUpAll(() async {
        final sv = await makeServices();
        p = sv.player;
        p.chunkedStreams = true;
      });
      tearDownAll(() {
        ByteAudioHandler.webFallbackUrl = null;
        ByteAudioHandler.webCatalogueLength = null;
        p.chunkedStreams = false;
      });

      test('length cache miss: bounded probe se first play hi chunked', () async {
        var probes = 0;
        Duration? probeTimeout;
        ByteAudioHandler.webCatalogueLength = (_) => null;
        ByteAudioHandler.webFallbackUrl = (it, q) async =>
            Uri.parse('https://cdn.example/first501c.mp4?sig=${DateTime.now().microsecondsSinceEpoch}');
        p.catalogueLengthProbe = (url, {timeout = const Duration(seconds: 6)}) async {
          probes++;
          probeTimeout = timeout;
          return 4567890;
        };
        expect(p.catalogueProbeTimeout.inMilliseconds, lessThanOrEqualTo(1500));
        final source = await p.catalogueSourceForTest(song('first501c'), AudioQuality.normal);
        expect(source, isA<ChunkedHttpSource>(), reason: 'first play plain URI ruk-ruk path par na jaye');
        expect((source! as ChunkedHttpSource).length, 4567890);
        expect(probes, 1);
        expect(probeTimeout!.inMilliseconds, lessThanOrEqualTo(1500));
        // Agla play (naya signature, wahi path): cache hit, probe dobara nahi.
        final again = await p.catalogueSourceForTest(song('first501c'), AudioQuality.normal);
        expect(again, isA<ChunkedHttpSource>());
        expect(probes, 1, reason: 'length cache path par hit ho');
      });

      test('_linkAlive length mile toh probe bilkul nahi, first play chunked', () async {
        var probes = 0;
        ByteAudioHandler.webCatalogueLength = (link) =>
            link.path == '/alive501c.mp4' ? 7777777 : null;
        ByteAudioHandler.webFallbackUrl = (it, q) async =>
            Uri.parse('https://cdn.example/alive501c.mp4?sig=x');
        p.catalogueLengthProbe = (url, {timeout = const Duration(seconds: 6)}) async {
          probes++;
          return 1;
        };
        final source = await p.catalogueSourceForTest(song('alive501c'), AudioQuality.high);
        expect(source, isA<ChunkedHttpSource>());
        expect((source! as ChunkedHttpSource).length, 7777777);
        expect(probes, 0, reason: 'seekhi length par extra probe/start lag nahi');
      });

      test('probe fail: plain URI, fail yaad rahe (har play probe nahi)', () async {
        var probes = 0;
        ByteAudioHandler.webCatalogueLength = (_) => null;
        ByteAudioHandler.webFallbackUrl = (it, q) async =>
            Uri.parse('https://cdn.example/fail501c.mp4');
        p.catalogueLengthProbe = (url, {timeout = const Duration(seconds: 6)}) async {
          probes++;
          return null;
        };
        final source = await p.catalogueSourceForTest(song('fail501c'), AudioQuality.normal);
        expect(source, isA<UriAudioSource>(), reason: 'probe fail toh plain, gaana ruke nahi');
        final again = await p.catalogueSourceForTest(song('fail501c'), AudioQuality.normal);
        expect(again, isA<UriAudioSource>());
        expect(probes, 1, reason: 'fail 10 minute yaad: start lag repeat nahi');
      });

      test('probe throw kare toh bhi plain, catalogue source null nahi', () async {
        ByteAudioHandler.webCatalogueLength = (_) => null;
        ByteAudioHandler.webFallbackUrl = (it, q) async =>
            Uri.parse('https://cdn.example/throw501c.mp4');
        p.catalogueLengthProbe = (url, {timeout = const Duration(seconds: 6)}) async =>
            throw StateError('probe boom');
        final source = await p.catalogueSourceForTest(song('throw501c'), AudioQuality.normal);
        expect(source, isA<UriAudioSource>());
      });

      test('slow probe bounded: cap par plain, start lag cap se upar nahi', () async {
        ByteAudioHandler.webCatalogueLength = (_) => null;
        ByteAudioHandler.webFallbackUrl = (it, q) async =>
            Uri.parse('https://cdn.example/slow501c.mp4');
        p.catalogueProbeTimeout = const Duration(milliseconds: 120);
        addTearDown(() => p.catalogueProbeTimeout = const Duration(milliseconds: 1500));
        p.catalogueLengthProbe = (url, {timeout = const Duration(seconds: 6)}) async {
          await Future<void>.delayed(const Duration(milliseconds: 800));
          return 999999;
        };
        final sw = Stopwatch()..start();
        final source = await p.catalogueSourceForTest(song('slow501c'), AudioQuality.normal);
        expect(source, isA<UriAudioSource>(), reason: 'slow probe par plain hi sahi');
        expect(sw.elapsedMilliseconds, lessThan(500),
            reason: 'probe wait cap (120ms test) se bandha ho: ${sw.elapsedMilliseconds}ms');
      });
    });
  });

  group('3 streams race-cancel', () {
    test('cancel attempt ke dauraan: generic catch mein retry nahi', () async {
      var cancelled = false;
      var playerCalls = 0;
      final net = FakeNet((r, body) {
        if (r.url.toString().contains('/player')) {
          playerCalls++;
          cancelled = true; // race haar gaya, phir request fail hui
          throw Exception('network boom');
        }
        return catalogue(r, body);
      });
      final resolver = StreamResolver(InnerTube(net), retryPause: Duration.zero);
      await expectLater(
        resolver.resolve('cancel501ca', AudioQuality.normal, cancelled: () => cancelled),
        throwsStateError,
      );
      expect(playerCalls, 1,
          reason: 'cancelled resolve attempt 2 / agla client na chalaye');
    });

    test('cancel probe ke dauraan: sweep/return nahi, turant bahar', () async {
      var cancelled = false;
      var playerCalls = 0;
      var mediaCalls = 0;
      final net = FakeNet((r, body) {
        final u = r.url.toString();
        if (u.contains('/player')) playerCalls++;
        if (u.contains('media.example')) {
          mediaCalls++;
          cancelled = true; // probe chalte race haar gaya
          return NetResponse(206, const {}, Uint8List(2048));
        }
        return catalogue(r, body);
      });
      final resolver = StreamResolver(InnerTube(net), retryPause: Duration.zero);
      await expectLater(
        resolver.resolve('cancel501cb', AudioQuality.normal, cancelled: () => cancelled),
        throwsStateError,
      );
      expect(playerCalls, 1);
      expect(mediaCalls, 1);
      expect(resolver.cached('cancel501cb'), isNull,
          reason: 'haar chuka race cache side-effect na kare');
    });

    test('cancel sweep ke dauraan: sweep probe nahi, sweepTimeout wait nahi', () async {
      var cancelled = false;
      var playerCalls = 0;
      var mediaCalls = 0;
      final net = FakeNet((r, body) {
        final u = r.url.toString();
        if (u.contains('media.example')) {
          mediaCalls++;
          return NetResponse(206, const {}, Uint8List(2048));
        }
        if (u.contains('/player')) {
          playerCalls++;
          if (playerCalls == 1) return jsonRes(oneFormatPlayer('cancel501cc', 128000));
          cancelled = true; // sweep chalte race haar gaya
          return jsonRes(oneFormatPlayer('cancel501cc', 256000));
        }
        return catalogue(r, body);
      });
      final resolver = StreamResolver(InnerTube(net), retryPause: Duration.zero);
      final sw = Stopwatch()..start();
      await expectLater(
        resolver.resolve('cancel501cc', AudioQuality.high, cancelled: () => cancelled),
        throwsStateError,
      );
      expect(mediaCalls, 1,
          reason: 'sirf pehle stream ka probe; sweep probe bandwidth na khaye');
      expect(sw.elapsedMilliseconds, lessThan(900),
          reason: 'cancelled sweep poora sweepTimeout (1.2s) na atke');
      expect(resolver.cached('cancel501cc'), isNull);
    });

    test('cancelled entry par cache hit bhi nahi milta', () async {
      var playerCalls = 0;
      final net = FakeNet((r, body) {
        if (r.url.toString().contains('/player')) playerCalls++;
        return catalogue(r, body);
      });
      final resolver = StreamResolver(InnerTube(net), retryPause: Duration.zero);
      final s = await resolver.resolve('cancel501cd', AudioQuality.normal);
      expect(s.bitrate, isNotNull);
      final callsAfterFirst = playerCalls;
      await expectLater(
        resolver.resolve('cancel501cd', AudioQuality.normal, cancelled: () => true),
        throwsStateError,
      );
      expect(playerCalls, callsAfterFirst);
    });
  });
}
