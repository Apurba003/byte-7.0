// © 2026 Apurba Laskar
// 5.0.1 Scope B: stutter ranked fixes + lyrics/glass jank +
// downloads watchdog + connect order.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:byte/core/innertube.dart';
import 'package:byte/core/models.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/data/cloud_sync.dart';
import 'package:byte/data/downloads.dart';
import 'package:byte/data/settings.dart';
import 'package:byte/player/chunked_source.dart';
import 'package:byte/ui/lyrics_view.dart' show LyricsPace;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'helpers.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n'); // Windows CRLF checkout
Item song(String id) => Item(kind: ItemKind.song, id: id, title: 'Song $id', artists: const [ArtistRef('A')]);

Future<void> until(bool Function() ok, {String what = 'condition'}) async {
  for (var i = 0; i < 200; i++) {
    if (ok()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('timed out waiting for $what');
}

class _RealHttpOverrides extends HttpOverrides {}

// ── connect harness (cloud_sync_test wala MemServer, chhota) ──
class MemServer {
  final Map<String, Map<String, SyncRow>> byUser = {};
  int seq = 0;
  final _ping = StreamController<String>.broadcast();
  void push(String uid, List<SyncRow> rows) {
    final m = byUser.putIfAbsent(uid, () => {});
    for (final r in rows) {
      final k = '${r.collection}|${r.id}';
      final cur = m[k];
      if (cur != null && r.updatedAt <= cur.updatedAt) continue;
      m[k] = SyncRow(
        collection: r.collection,
        id: r.id,
        payload: r.deleted ? null : r.payload,
        updatedAt: r.updatedAt,
        deleted: r.deleted,
        device: r.device,
        seq: ++seq,
      );
    }
    _ping.add(uid);
  }

  List<SyncRow> pull(String uid, int after, int limit) {
    final l = (byUser[uid]?.values ?? const <SyncRow>[]).where((r) => r.seq > after).toList()..sort((a, b) => a.seq.compareTo(b.seq));
    return l.take(limit).toList();
  }
}

class MemBackend implements SyncBackend {
  final MemServer server;
  final String uid;
  MemBackend(this.server, this.uid);
  @override
  Future<void> push(List<SyncRow> rows) async => server.push(uid, [
    for (final r in rows) SyncRow.fromJson(jsonDecode(jsonEncode({...r.toJson(), 'seq': 0})) as Map),
  ]);
  @override
  Future<List<SyncRow>> pull(int afterSeq, {int limit = 500}) async => server.pull(uid, afterSeq, limit);
  @override
  Stream<void> changes() => server._ping.stream.where((u) => u == uid).map((_) {});
  @override
  Future<void> close() async {}
}

int _devN = 0;
Future<CloudSync> device(MemServer server, String name, int Function() clock) async {
  _devN++;
  final s = CloudSync(
    backendFor: () => MemBackend(server, 'user-1'),
    deviceId: 'dev-$name$_devN',
    deviceName: () => name,
    debounce: const Duration(hours: 1),
    lazyEvery: const Duration(hours: 1),
    clock: clock,
    boxPrefix:
        'b501_${name}_$_devN'
        '_',
  );
  await s.open();
  await s.start('user-1');
  return s;
}

void main() {
  group('stutter ranked', () {
    test('mid-song quality upgrade default OFF, web kabhi nahi', () {
      expect(Settings().qualityUpgrade, isFalse);
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('if (kIsWeb || webLockMode) return;'));
      expect(h, contains('Duration stallTimeout = const Duration(seconds: 10)'));
      expect(h, contains('_downgradeCount < 2')); // dusra downgrade allow
      expect(h, contains('_bufferAheadMs < 90000')); // automix fetch gate
      expect(h, contains('current.value?.id == it.id) return false')); // 7.0: current duplicate fetch bilkul band
      expect(h, contains('_bufferedToEnd || ms - pos < 12000')); // idle preload
      expect(h, contains('webCachedUrl')); // cached catalogue race skip
      expect(h, contains('cancelled: () => decided')); // race loser cancel
    });

    test('chunked: pehla piece 64KB, sub-chunk emit, tries 2, shared client', () async {
      final body = Uint8List.fromList(List.generate(400000, (i) => i & 0xff));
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
      final url = Uri.parse('http://127.0.0.1:${server.port}/s');
      final s = ChunkedHttpSource(url, length: body.length, mime: 'audio/mp4');
      expect(s.tries, 2);
      expect(identical(ChunkedHttpSource.sharedClient, ChunkedHttpSource.sharedClient), isTrue);
      final got = await HttpOverrides.runWithHttpOverrides(
        () async => (await s.request()).stream.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d)),
        _RealHttpOverrides(),
      );
      expect(got.takeBytes(), body);
      expect(ranges.first, 'bytes=0-65535');
      expect(ranges[1], 'bytes=65536-327679');
    });

    test('chunked: pehla sub-chunk piece complete hone se pehle milta hai', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        final r = req.headers.value(HttpHeaders.rangeHeader) ?? '';
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(r)!;
        final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
        req.response.statusCode = 206;
        req.response.contentLength = b - a + 1;
        req.response.add(List<int>.filled(16384, 7));
        await req.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        req.response.add(List<int>.filled(b - a + 1 - 16384, 7));
        await req.response.close();
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });
      final s = ChunkedHttpSource(Uri.parse('http://127.0.0.1:${server.port}/s'), length: 65536, mime: 'audio/mp4');
      final sw = Stopwatch()..start();
      final first = await HttpOverrides.runWithHttpOverrides(
        () async => (await s.request()).stream.first.timeout(const Duration(seconds: 3)),
        _RealHttpOverrides(),
      );
      expect(first.length, greaterThan(0));
      expect(sw.elapsedMilliseconds, lessThan(500), reason: 'sub-chunk emit nahi hua: ${sw.elapsedMilliseconds}ms');
    });

    test('resolver cancelled: race haar gaya toh koi client request nahi', () async {
      var calls = 0;
      final net = FakeNet((r, body) {
        calls++;
        return catalogue(r, body);
      });
      final resolver = StreamResolver(InnerTube(net), retryPause: Duration.zero);
      await expectLater(resolver.resolve('abc12345678', AudioQuality.normal, cancelled: () => true), throwsStateError);
      expect(calls, 0);
      expect(resolver.sweepTimeout.inMilliseconds, lessThanOrEqualTo(1200));
    });
  });

  group('lyrics/glass jank', () {
    test('pace 33ms app / 40ms web, pills lite, blur sirf d=2 bina animate', () {
      expect(LyricsPace.playingStepMs, 33);
      expect(src('lib/ui/lyrics_view.dart'), contains('lite: true, // 5.0.1: chhota tool button'));
      expect(src('lib/ui/lyrics_view.dart'), contains('d != 2 ? 0.0 : 0.9'));
      expect(src('lib/ui/now_playing.dart'), contains("key: const ValueKey('lyrics-full-controls')"));
      expect(src('lib/ui/shell.dart'), contains('RepaintBoundary(child: _MiniProgress'));
      expect(src('lib/ui/shell.dart'), contains('blur: 6')); // 7.0 mini sigma<=6
      expect(src('lib/ui/screens/search_screen.dart'), contains('lite: true'));
    });
  });

  group('downloads watchdog', () {
    late Downloads d;
    setUp(() async {
      final sv = await makeServices();
      d = sv.downloads;
      d.stallTimeout = const Duration(milliseconds: 300);
      d.webStallTimeout = const Duration(milliseconds: 400);
      d.retryDelay = (_) => const Duration(milliseconds: 10);
      d.webSpacing = Duration.zero;
    });

    test('web stall timeout >180s default', () async {
      final sv = await makeServices();
      expect(sv.downloads.webStallTimeout.inSeconds, greaterThan(180));
    });

    test('policy pause stall nahi: attempt burn nahi hota', () async {
      d.debugRunner = (t, progress) async {
        t.policyHold = true; // rateCap -1 wala hold
        await Future<void>.delayed(const Duration(milliseconds: 900)); // stall 300 se 3x
        t.policyHold = false;
        progress(1);
      };
      d.enqueue([song('pol1')]);
      await until(() => d.task('pol1')?.state == DlState.done, what: 'policy done');
      expect(d.task('pol1')!.attempts, 1);
    });

    test('resume policy-hold wale ko requeue nahi karta, web limit maanta hai', () async {
      final gate = Completer<void>();
      d.debugRunner = (t, progress) async {
        t.policyHold = true;
        await gate.future;
        progress(1);
      };
      d.enqueue([song('pol2')]);
      await until(() => d.task('pol2')?.state == DlState.running, what: 'running');
      d.task('pol2')!.lastActivity = DateTime.now().subtract(const Duration(hours: 1));
      d.resumeDownloads();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(d.task('pol2')!.state, DlState.running);
      expect(d.task('pol2')!.attempts, 1);
      gate.complete();
      await until(() => d.task('pol2')?.state == DlState.done, what: 'done');
    });

    test('delete running ka token free + pump: queued turant chale', () async {
      d.playbackStreaming = () => true; // ek-ek karke
      final gate = Completer<void>();
      d.debugRunner = (t, progress) async {
        if (t.item.id == 'hang') await gate.future;
        progress(1);
      };
      d.enqueue([song('hang'), song('next1')]);
      await until(() => d.task('hang')?.state == DlState.running, what: 'hang running');
      await d.delete('hang');
      await until(() => d.task('next1')?.state == DlState.done, what: 'next done bina hang khatam hue');
      gate.complete();
    });

    test('retry sirf failed ka', () async {
      var tries = 0;
      d.debugRunner = (t, progress) async {
        tries++;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        progress(1);
      };
      d.enqueue([song('r1')]);
      await until(() => d.task('r1')?.state == DlState.running, what: 'running');
      d.retry('r1'); // running par retry: kuch nahi hona chahiye
      await until(() => d.task('r1')?.state == DlState.done, what: 'done');
      expect(tries, 1);
      d.retry('r1'); // done par bhi nahi
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(tries, 1);
    });

    test('fetchToFile policy pause: heartbeat + hold callback, phir pura', () async {
      final data = List<int>.filled(64 * 1024, 3);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        req.response.statusCode = 206;
        req.response.contentLength = data.length;
        req.response.add(data);
        await req.response.close();
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });
      final out = File('${Directory.systemTemp.path}/byte501_${DateTime.now().microsecondsSinceEpoch}.bin');
      addTearDown(() => out.delete().catchError((_) => out));
      var cap = -1;
      var beats = 0;
      final holds = <bool>[];
      Timer(const Duration(milliseconds: 700), () => cap = 0);
      await HttpOverrides.runWithHttpOverrides(
        () => fetchToFile(
          Uri.parse('http://127.0.0.1:${server.port}/song'),
          out,
          data.length,
          null,
          (_) {},
          rateCap: () => cap,
          onActivity: () => beats++,
          onPolicyHold: holds.add,
        ),
        _RealHttpOverrides(),
      );
      expect(await out.length(), data.length);
      expect(beats, greaterThan(1), reason: 'pause ke dauraan heartbeat nahi aaya');
      expect(holds, [true, false]);
    });
  });

  group('connect order', () {
    setUpAll(() {
      Hive.init(Directory.systemTemp.createTempSync('byte_501_').path);
    });

    test('two-pass + controller defer + per-from + stable order', () async {
      final server = MemServer();
      var t = 1000000;
      int clock() => t += 1000;
      final a = await device(server, 'Alpha', clock);
      final b = await device(server, 'Beta', clock);
      final c = await device(server, 'Gamma', clock);
      // A active, B/C controller.
      await a.claimActive();
      await a.syncNow();
      await b.syncNow();
      await c.syncNow();
      expect(b.isController, isTrue);
      // C command B ko (B controller hai): defer, seen mark nahi.
      final gotB = <String>[];
      b.onConnectCommand = (cmd) => gotB.add(cmd.action);
      await c.sendCommand(b.deviceId, 'next');
      await c.syncNow();
      await b.syncNow();
      expect(gotB, isEmpty, reason: 'controller par command baja');
      // Playback B par aaya: deferred command ab chale.
      await b.claimActive();
      expect(gotB, ['next']);
      // Per-from: A aur C dono B ko command bhejein, dono pahunchein
      // (ek row hoti toh ek overwrite ho jata).
      await a.sendCommand(b.deviceId, 'pause');
      await c.sendCommand(b.deviceId, 'play');
      await a.syncNow();
      await c.syncNow();
      await b.syncNow();
      expect(gotB, containsAll(['pause', 'play']));
      // Stable order: active (Beta) pehle, phir naam.
      await a.syncNow();
      await b.syncNow();
      await c.syncNow();
      final names = b.devices.value.map((d) => d.name).toList();
      expect(names.first, 'Beta');
      expect(names.sublist(1), [...names.sublist(1)]..sort());
    });
  });
}
