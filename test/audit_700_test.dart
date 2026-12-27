// © 2026 Apurba Laskar
// 7.0 DEV team 1 (audio engine + version/workflows) audit:
// version 7.0.0+700, web earn band/start pin, pickLink no-upward,
// watchdog naram, automix Simple no-fetch, prefer-lossless sach,
// gapless toggle, ghost download reconcile, secrets device-local.
// Original implementation hi hai — kisi aur app ka code/assets nahi.
import 'dart:io';
import 'dart:typed_data';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/brand.dart';
import 'package:byte/core/models.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/core/web_stream_fallback.dart';
import 'package:byte/data/addons.dart';
import 'package:byte/data/cloud_sync.dart';
import 'package:byte/data/library.dart';
import 'package:byte/player/byte_handler.dart';
import 'package:byte/player/chunked_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  group('version 7.0.0+700 har jagah', () {
    test('brand/pubspec/workflows/README/installer', () {
      expect(Brand.version, '7.0.0');
      expect(Brand.appName, 'Byte');
      expect(Brand.owner, 'Apurba Laskar');
      expect(src('pubspec.yaml'), contains('version: 7.0.0+700'));
      expect(src('.github/workflows/build.yml'), contains('Build Byte 7.0 APK'));
      expect(src('.github/workflows/build.yml'), contains('v7.0.'));
      expect(
        src('.github/workflows/pages.yml'),
        contains('--base-href /byte-7.0/'),
      );
      // Windows tag pubspec se windows-v7.0.0 banta hai.
      expect(
        src('.github/workflows/build-windows.yml'),
        contains('windows-v7.0.0'),
      );
      expect(
        src('.github/workflows/build-windows.yml'),
        contains(r'tag_name: windows-v${{ env.BYTE_VERSION }}'),
      );
      // desktop manual-only, duplicate Windows release nahi.
      final desktop = src('.github/workflows/desktop.yml');
      expect(desktop, contains('MANUAL ONLY'));
      expect(desktop, contains('workflow_dispatch:'));
      expect(desktop, isNot(contains('push:')));
      expect(src('installer/byte.iss'), contains('#define AppVer "7.0.0"'));
      final readme = src('README.md');
      expect(readme, contains('# Byte 7.0'));
      expect(readme, contains('apurba003.github.io/byte-7.0/'));
      expect(readme, isNot(contains('byte-6.0')));
      expect(readme, isNot(contains('Byte 5.0 (5.0.0+500)')));
      expect(readme, contains('AAC up to 320 kbps'));
      expect(readme, contains('browser ke Downloads'));
    });
  });

  group('web/iPhone start pin + earn band', () {
    test('webStartQuality normal pin, manual ke baad chuni quality', () {
      expect(
        ByteAudioHandler.webStartQuality(ceiling: AudioQuality.high),
        AudioQuality.normal,
        reason: 'web start 160 pin, 320 seedha nahi',
      );
      expect(
        ByteAudioHandler.webStartQuality(ceiling: AudioQuality.lossless),
        AudioQuality.normal,
      );
      expect(
        ByteAudioHandler.webStartQuality(ceiling: AudioQuality.low),
        AudioQuality.low,
        reason: 'ceiling neeche ho toh wahi',
      );
      expect(
        ByteAudioHandler.webStartQuality(
          ceiling: AudioQuality.high,
          manual: true,
          cap: AudioQuality.high,
        ),
        AudioQuality.high,
        reason: 'manual switch ke baad pin nahi rokta',
      );
    });

    test('ceiling: mobile par mobile, type na mile toh normal', () {
      expect(
        ByteAudioHandler.ceilingForConnection(
          onWifi: false,
          wifi: AudioQuality.high,
          mobile: AudioQuality.normal,
        ),
        AudioQuality.normal,
        reason: 'mobile data par wifiQuality nahi',
      );
      expect(
        ByteAudioHandler.ceilingForConnection(
          onWifi: null,
          wifi: AudioQuality.high,
          mobile: AudioQuality.high,
        ),
        AudioQuality.normal,
        reason: 'connection type na mile toh normal ceiling',
      );
      expect(
        ByteAudioHandler.ceilingForConnection(
          onWifi: true,
          wifi: AudioQuality.high,
          mobile: AudioQuality.normal,
        ),
        AudioQuality.high,
      );
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('webStartQuality('));
      expect(h, contains('timeout: const Duration(milliseconds: 2500)'),
          reason: 'web catalogue timeout 4s -> 2.5s');
      expect(h, isNot(contains('_adaptive(qualityOverride ?? settings.wifiQuality)')),
          reason: 'wifiQuality hamesha wala bug gaya');
    });

    test('earn sirf native+wifi, stall ke baad session band', () {
      expect(
        ByteAudioHandler.earnAllowed(
          isWeb: true,
          onWifi: true,
          sessionEarnOff: false,
        ),
        isFalse,
        reason: 'web earn band',
      );
      expect(
        ByteAudioHandler.earnAllowed(
          isWeb: false,
          onWifi: false,
          sessionEarnOff: false,
        ),
        isFalse,
        reason: 'mobile data par earn nahi',
      );
      expect(
        ByteAudioHandler.earnAllowed(
          isWeb: false,
          onWifi: true,
          sessionEarnOff: true,
        ),
        isFalse,
        reason: 'stall ke baad session-bhar band',
      );
      expect(
        ByteAudioHandler.earnAllowed(
          isWeb: false,
          onWifi: true,
          sessionEarnOff: false,
        ),
        isTrue,
      );
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('_earnOffSession = true'));
      expect(h, isNot(contains('Duration(minutes: 30)')),
          reason: '30 min cooldown gaya');
      expect(h, contains('_bufferAheadMs < 60000'),
          reason: 'earn buffer-ahead sustained saboot sakht');
      expect(h, contains('if (_stableCredits < 2) return;'),
          reason: 'do stable gaane phir bhi chahiye');
    });
  });

  group('pickLink no-upward + catalogue fan-out/probe', () {
    test('maangi quality se upar kabhi nahi, neeche chalega', () {
      final links = {'low': 'l', 'normal': 'n', 'high': 'h'};
      expect(WebStreamFallback.pickLink(links, AudioQuality.normal), 'n');
      expect(WebStreamFallback.pickLink(links, AudioQuality.low), 'l');
      expect(
        WebStreamFallback.pickLink({'high': 'h'}, AudioQuality.normal),
        isNull,
        reason: 'sirf 320 hai aur 160 maanga: upward fallback nahi',
      );
      expect(
        WebStreamFallback.pickLink({'low': 'l'}, AudioQuality.high),
        'l',
        reason: 'neeche wala chalega',
      );
      expect(WebStreamFallback.pickLink(const {}, AudioQuality.high), isNull);
    });

    test('fan-out 3, probe chosen link (dead toh neeche wala bhi probe), cached race skip', () {
      final f = src('lib/core/web_stream_fallback.dart');
      expect(f, contains('}.take(3).toList();'), reason: 'round1 fan-out 5->3');
      expect(f, contains('var chosen = pickLink(links, q);'),
          reason: 'probe chosen link par');
      expect(f, contains('while (chosen != null && !await _linkAlive(chosen))'),
          reason: 'chosen dead toh neeche wala bhi probe karke hi, sab dead toh null');
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('webCachedUrl?.call(it, _adaptive(wantQ)) != null'),
          reason: 'cached catalogue link ho toh YouTube race skip');
    });
  });

  group('watchdog naram + Android buffer', () {
    test('episode 2s+, reload sirf 3 episode ya 8s+', () {
      expect(
        ByteAudioHandler.rebufferEpisodeCounts(
          const Duration(milliseconds: 500),
        ),
        isFalse,
      );
      expect(
        ByteAudioHandler.rebufferEpisodeCounts(const Duration(seconds: 2)),
        isTrue,
      );
      expect(
        ByteAudioHandler.downgradeReloadDue(
          episodes: 2,
          lasted: const Duration(seconds: 3),
        ),
        isFalse,
        reason: '2 episode par cap agle gaane par, reload nahi',
      );
      expect(
        ByteAudioHandler.downgradeReloadDue(
          episodes: 3,
          lasted: const Duration(seconds: 2),
        ),
        isTrue,
      );
      expect(
        ByteAudioHandler.downgradeReloadDue(
          episodes: 1,
          lasted: const Duration(seconds: 8),
        ),
        isTrue,
      );
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('bufferForPlaybackDuration: Duration(seconds: 2)'));
      expect(
        h,
        contains('bufferForPlaybackAfterRebufferDuration: Duration(seconds: 5)'),
      );
      expect(h, contains('cap-first'), reason: 'downgrade pehle cap par');
    });
  });

  group('chunked pipeline + 200 plain fallback', () {
    test('audio 200 par plain stream, recovery reload nahi', () async {
      final body = Uint8List.fromList(List.generate(300000, (i) => i & 0xff));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        // Range ignore: hamesha 200 + poori file, audio type ke saath.
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType('audio', 'mp4');
        req.response.contentLength = body.length;
        req.response.add(body);
        await req.response.close();
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });
      final s = ChunkedHttpSource(
        Uri.parse('http://127.0.0.1:${server.port}/s_160.mp4'),
        length: body.length,
        mime: 'audio/mp4',
      );
      final got = await HttpOverrides.runWithHttpOverrides(
        () async => (await s.request()).stream.fold<BytesBuilder>(
          BytesBuilder(),
          (b, d) => b..add(d),
        ),
        _RealHttpOverrides(),
      );
      expect(got.takeBytes(), body, reason: '200 plain mode poora gaana de');
      // Seek wala hissa bhi: beech se maango, skip karke wahi mile.
      final s2 = ChunkedHttpSource(
        Uri.parse('http://127.0.0.1:${server.port}/s_160.mp4'),
        length: body.length,
        mime: 'audio/mp4',
      );
      final part = await HttpOverrides.runWithHttpOverrides(
        () async => s2.pieces(100000, 200000).fold<BytesBuilder>(
          BytesBuilder(),
          (b, d) => b..add(d),
        ),
        _RealHttpOverrides(),
      );
      expect(part.takeBytes(), body.sublist(100000, 200000));
    });

    test('2-piece prefetch: agla piece boundary se pehle maanga jaye',
        () async {
      final body = Uint8List.fromList(List.generate(900000, (i) => i & 0xff));
      final ranges = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        final r = req.headers.value(HttpHeaders.rangeHeader) ?? '';
        ranges.add(r);
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(r)!;
        final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
        req.response.statusCode = 206;
        req.response.contentLength = b - a + 1;
        req.response.add(body.sublist(a, b + 1));
        await req.response.close();
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });
      final s = ChunkedHttpSource(
        Uri.parse('http://127.0.0.1:${server.port}/s'),
        length: body.length,
        mime: 'audio/mp4',
      );
      final got = await HttpOverrides.runWithHttpOverrides(
        () async => (await s.request()).stream.fold<BytesBuilder>(
          BytesBuilder(),
          (b, d) => b..add(d),
        ),
        _RealHttpOverrides(),
      );
      expect(got.takeBytes(), body, reason: 'pipeline mein gap/repeat nahi');
      expect(ranges.first, 'bytes=0-65535');
      expect(ranges, contains('bytes=65536-327679'));
      final cs = src('lib/player/chunked_source.dart');
      expect(cs, contains('2-piece prefetch pipeline'));
      expect(cs, contains('index >= 8 ? chunk * 2 : chunk'),
          reason: 'healthy par piece bada');
    });
  });

  group('automix Simple no-fetch + current duplicate band', () {
    test('gate source: Simple band, current band, 90s/to-end gate', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('if (!settings.automixSmart) return false;'),
          reason: 'Simple mode analysis fetch band');
      expect(h, contains('current.value?.id == it.id) return false'),
          reason: 'current-song duplicate fetch band');
      expect(h, contains('_bufferAheadMs < 90000'),
          reason: 'fetch gate buffer-to-end ya >=90s hi');
      final svc = src('lib/automix/automix_service.dart');
      expect(svc, contains('if (path == null && !settings.automixSmart)'),
          reason: 'service level par bhi Simple fetch band');
    });
  });

  group('prefer-lossless sach', () {
    test('toggle ON: ceiling normal par bhi asal lossless pehle', () {
      final streams = <Map>[
        {'url': 'a.m4a', 'codec': 'aac', 'bitrate': 160000},
        {'url': 'b.flac', 'codec': 'flac', 'bitrate': 900000},
        {'url': 'c.m4a', 'codec': 'aac', 'bitrate': 320000},
      ];
      expect(
        Addons.bestStreamOf(
          streams,
          quality: AudioQuality.normal,
          preferLossless: true,
        )['url'],
        'b.flac',
        reason: 'ceiling==lossless shart hati',
      );
      expect(
        Addons.bestStreamOf(
          streams,
          quality: AudioQuality.normal,
          preferLossless: false,
        )['url'],
        'a.m4a',
        reason: 'toggle OFF: ceiling ke andar sabse high',
      );
      final a = src('lib/data/addons.dart');
      expect(a, contains('final wantLossless = preferLossless;'));
      expect(
        a,
        isNot(contains('quality == AudioQuality.lossless && preferLossless()')),
      );
      // Start pin alag: web start phir bhi normal.
      expect(
        ByteAudioHandler.webStartQuality(ceiling: AudioQuality.lossless),
        AudioQuality.normal,
      );
    });
  });

  group('gapless toggle reachable, default OFF', () {
    test('settings playback mein toggle, lab default OFF', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.gapless, isFalse);
      expect(lab.keepTogether('alb', 'alb'), isFalse);
      lab.gapless = true;
      expect(lab.keepTogether('alb', 'alb'), isTrue);
      final sp = src('lib/ui/screens/settings_pages.dart');
      expect(sp, contains('Keep gapless albums intact'));
      expect(sp, contains('s.lab.gapless'));
    });
  });

  group('ghost download reconcile', () {
    test('missing/truncated record prune, asal file bacha rahe', () async {
      final dir = Directory.systemTemp.createTempSync('byte_700_ghost_');
      Hive.init(dir.path);
      final lib = Library();
      await lib.open();
      Item song(String id) => Item(
        kind: ItemKind.song,
        id: id,
        title: 'Song $id',
        artists: const [ArtistRef('A')],
        durationSec: 200,
      );
      final real = File('${dir.path}/real.m4a')
        ..writeAsBytesSync(List<int>.filled(5000, 7));
      final trunc = File('${dir.path}/trunc.m4a')
        ..writeAsBytesSync(List<int>.filled(100, 7));
      await lib.putDownload(DownloadRecord(
        item: song('real0000001'),
        path: real.path,
        bytes: 5000,
        mime: 'audio/mp4',
        at: DateTime.now(),
      ));
      await lib.putDownload(DownloadRecord(
        item: song('ghost000001'),
        path: '${dir.path}/gayab.m4a',
        bytes: 5000,
        mime: 'audio/mp4',
        at: DateTime.now(),
      ));
      await lib.putDownload(DownloadRecord(
        item: song('trunc000001'),
        path: trunc.path,
        bytes: 5000,
        mime: 'audio/mp4',
        at: DateTime.now(),
      ));
      final pruned = await lib.reconcileGhostDownloads();
      expect(pruned, 2, reason: 'ghost + truncated prune');
      expect(lib.isDownloaded('real0000001'), isTrue);
      expect(lib.isDownloaded('ghost000001'), isFalse,
          reason: 'ab dobara download ho sakega');
      expect(lib.isDownloaded('trunc000001'), isFalse);
      await Hive.close();
      dir.deleteSync(recursive: true);
    });
  });

  group('settings secrets device-local + 7.0 migration', () {
    test('deviceSettings mein secrets/photo/migration flags', () {
      for (final k in [
        'ltKey',
        'mxmKey',
        'lfmKey',
        'ltUrl',
        'profilePhoto',
        'qBest228',
        'qLossless40',
        'lyrLook144',
        'clean600',
        'clean700',
      ]) {
        expect(CloudSync.deviceSettings, contains(k), reason: k);
      }
      final st = src('lib/data/settings.dart');
      expect(st, contains("clean700"));
      // 7.0 migration sirf flag: uske aas-paas koi choice overwrite nahi.
      final i = st.indexOf('7.0 migration');
      expect(st.substring(i, i + 400), isNot(contains('qWifi')));
      expect(st.substring(i, i + 400), isNot(contains('delete')));
    });
  });
}
