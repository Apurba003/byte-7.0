// © 2026 Apurba Laskar
// 5.0.1 DEV scope A: normal clean defaults + dummy sach.
// Loudness/spatial default OFF, stored default-equivalent ON ek baar
// clean501 migration se OFF (tuning preserve), custom tuning untouched.
// Dummy toggles/sliders/stats guess sach gate/label ke saath.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/core/platform_caps.dart';
import 'package:byte/core/quality_info.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/data/addons.dart' show SourceFormat;
import 'package:byte/ui/screens/settings_screen.dart' show qualityLabel;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n'); // Windows CRLF checkout

void main() {
  group('clean defaults', () {
    test('fresh: loudness OFF, spatial OFF, normal chain saaf', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.loudOn, isFalse);
      expect(lab.spatialMode, SpatialMode.off);
      expect(lab.spatialOn, isFalse);
      expect(lab.loudBassDb, 0);
      final c = lab.nativeConfig();
      expect(c['mbcOn'], isFalse);
      expect(c['spOn'], isFalse);
      expect(c['inputGain'], 0);
      expect(
        c['limiterOn'],
        isFalse,
        reason: 'kuch on hi nahi toh limiter bhi nahi',
      );
      // Tuning defaults on karne par wahi milte hain.
      expect(lab.loudMode, LoudMode.punchy);
      expect(lab.loudBoost, 4.5);
      expect(lab.loudComp, 0.3);
    });

    test('partySound absent par ldOn:false/spMode:0 synthesize', () {
      final host = AudioLab()..openForTest({});
      final sound = host.partySound();
      expect(sound['ldOn'], isFalse);
      expect(sound['spMode'], 0);
      // Guest ka apna ON host ke clean sound se band ho jaye.
      final guest = AudioLab()
        ..openForTest({
          'ldOn': true,
          'ldBoost': 7.0,
          'spMode': 2,
          'spStr': 0.9,
          'clean501': true,
          'clean600': true, // migration ke baad ki apni pasand
        });
      guest.borrow(sound);
      expect(guest.loudOn, isFalse);
      expect(guest.spatialMode, SpatialMode.off);
      guest.restoreOwn();
      expect(guest.loudOn, isTrue, reason: 'apna sound exact wapas');
      expect(guest.spatialMode, SpatialMode.concert);
    });
  });

  group('clean501 migration: loudness', () {
    test('stored default-equivalent ON -> OFF, tuning preserve', () {
      for (final m in <Map<String, Object?>>[
        {'ldOn': true},
        {'ldOn': true, 'ldMode': 1},
        {'ldOn': true, 'ldBoost': 4.5},
        {'ldOn': true, 'ldComp': 0.3},
        {
          'ldOn': true,
          'ldMode': 1,
          'ldBoost': 4.5,
          'ldComp': 0.3,
          'ldBass': null,
        },
        // Purane default chain: 307/403 ke baad default-equivalent.
        {'ldOn': true, 'ldMode': 1, 'ldBoost': 6.0, 'ldComp': 0.5},
        {'ldOn': true, 'ldMode': 1, 'ldBoost': 4.0, 'ldComp': 0.35},
      ]) {
        final lab = AudioLab()..openForTest(m);
        expect(lab.loudOn, isFalse, reason: '$m');
        expect(lab.debugAll['clean501'], isTrue);
        // Tuning preserve: dobara on karne par wahi Punchy mile.
        expect(lab.loudBoost, 4.5, reason: '$m');
        expect(lab.loudComp, 0.3, reason: '$m');
      }
    });

    test('custom tuning: 6.0 migration neutral, flag ke baad untouched', () {
      for (final m in <Map<String, Object?>>[
        {'ldOn': true, 'ldMode': 3}, // Max khud chuna
        {'ldOn': true, 'ldMode': 0},
        {'ldOn': true, 'ldBoost': 7.0},
        {'ldOn': true, 'ldBoost': 4.0}, // comp default nahi, custom jodi
        {'ldOn': true, 'ldComp': 0.6},
        {'ldOn': true, 'ldBass': 2.0},
        {'ldOn': true, 'ldBass': 0.0}, // manual bass select kiya tha
      ]) {
        // 6.0 pehli baar: Audio Lab layer hati, stored ON neutral.
        final lab = AudioLab()..openForTest(m);
        expect(lab.loudOn, isFalse, reason: '6.0 neutral $m');
        // Migration ho chuka ho toh khud on ki pasand waisi rahe.
        final after = AudioLab()..openForTest({...m, 'clean600': true});
        expect(after.loudOn, isTrue, reason: 'custom $m untouched');
      }
    });

    test('ek hi baar: flag ke baad khud on kiya default-tuning ON rahe', () {
      final lab = AudioLab()
        ..openForTest({'ldOn': true, 'clean501': true, 'clean600': true});
      expect(lab.loudOn, isTrue, reason: 'migration ho chuka, user ki pasand');
      // Flag Hive persist wiring source mein hai (open par put).
      final s = src('lib/audiolab/audio_lab.dart');
      expect(s, contains("_migrateClean501();\n    _migrateClean600();\n    // Migration flag"));
      expect(s, contains("unawaited(_b?.put('v', jsonEncode(_m)));"));
    });
  });

  group('clean501 migration: spatial', () {
    test('spMode:1 + strength absent/0.4 -> Off, strength preserve', () {
      final a = AudioLab()..openForTest({'spMode': 1});
      expect(a.spatialMode, SpatialMode.off);
      final b = AudioLab()..openForTest({'spMode': 1, 'spStr': 0.4});
      expect(b.spatialMode, SpatialMode.off);
      expect(b.debugAll['spStr'], 0.4, reason: 'strength preserve');
      expect(b.spatialStrength, 0.4);
    });

    test('custom strength/mode: 6.0 neutral, flag ke baad untouched', () {
      // 6.0 pehli baar stored spatial neutral (clean normal).
      final a = AudioLab()..openForTest({'spMode': 1, 'spStr': 0.7});
      expect(a.spatialMode, SpatialMode.off, reason: '6.0 neutral');
      final aAfter = AudioLab()
        ..openForTest({'spMode': 1, 'spStr': 0.7, 'clean600': true});
      expect(
        aAfter.spatialMode,
        SpatialMode.wide,
        reason: 'custom strength = apni pasand',
      );
      for (final mode in [2, 3, 4]) {
        final lab = AudioLab()..openForTest({'spMode': mode, 'clean600': true});
        expect(lab.spatialMode.index, mode);
      }
      final flagged = AudioLab()
        ..openForTest({'spMode': 1, 'clean501': true, 'clean600': true});
      expect(
        flagged.spatialMode,
        SpatialMode.wide,
        reason: 'flag ke baad khud chuna Wide rahe',
      );
    });
  });

  group('dummy sach: toggles sirf Android', () {
    tearDown(() {
      debugPretendWeb = false;
      debugDefaultTargetPlatformOverride = null;
    });

    test('onAndroid: Android app hi true, browser/iPhone/computer false', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      debugPretendWeb = false;
      expect(onAndroid, isTrue);
      debugPretendWeb = true;
      expect(onAndroid, isFalse, reason: 'Android browser Android app nahi');
      debugPretendWeb = false;
      for (final p in [
        TargetPlatform.iOS,
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = p;
        expect(onAndroid, isFalse, reason: '$p');
      }
    });

    test('gate + sach note wiring (Audio Lab restore, 7.0)', () {
      expect(File('lib/ui/screens/audio_lab_screen.dart').existsSync(), isTrue);
      final settings = src('lib/ui/screens/settings_pages.dart');
      expect(
        settings,
        contains("onAndroid ? (v) => st.preferUsbDac = v : null"),
      );
      expect(settings, contains("onAndroid ? (v) => st.bitPerfect = v : null"));
      expect(settings, contains('Android app only'));
      final parts = src('lib/ui/player_parts.dart');
      expect(parts, contains("onAndroid ? (v) => st.bitPerfect = v : null"));
      expect(parts, contains("onAndroid ? (v) => st.preferUsbDac = v : null"));
      expect(parts, contains('Android app only'));
    });
  });

  group('dummy sach: compression/reverb/crossfeed caps gate', () {
    test(
      'compression cap: Android/Linux true, web/iPhone/Windows/Mac false',
      () {
        expect(SoundCaps.android.compression, isTrue);
        expect(
          SoundCaps.desktop.compression,
          isTrue,
          reason: 'Linux mpv acompressor',
        );
        expect(SoundCaps.web.compression, isFalse);
        expect(SoundCaps.ios.compression, isFalse);
        expect(
          SoundCaps.desktopPlain.compression,
          isFalse,
          reason: 'Windows volume-boost, MBC nahi',
        );
        expect(SoundCaps.mac.compression, isFalse);
      },
    );

    test('reverb/crossfeed/compression sliders caps-gated (7.0)', () {
      // 7.0 restore: sliders Audio Lab mein hain, har ek caps se
      // gate — dummy slider nahi, sach note ke saath.
      final lab = src('lib/ui/screens/audio_lab_screen.dart');
      expect(lab, contains('caps.reverb ? (v) => lab.reverbOn = v : null'));
      expect(lab, contains('caps.crossfeed ? (v) => lab.crossfeedOn = v : null'));
      expect(lab, contains('caps.compression'));
      expect(lab, contains('caps.note'));
    });
  });

  group('stats guess sach', () {
    AudioStream stream({
      int? bitrate,
      String mime = 'audio/mp4; codecs="mp4a.40.2"',
    }) => AudioStream(
      itag: 0,
      url: 'https://example.invalid/a',
      mime: mime,
      bitrate: bitrate,
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      client: 'Web',
    );

    test('bitrate null: badge sirf AAC, label/stats mein kbps guess nahi', () {
      final st = stream(bitrate: null);
      expect(st.qualityLabel, 'AAC');
      expect(
        qualityBadgeLabel(
          codec: st.codecLabel,
          lossless: st.lossless,
          bitrate: st.bitrate,
        ),
        'AAC',
      );
      final line = nerdStatsLine(
        codec: st.codecLabel,
        lossless: false,
        bitrate: st.bitrate,
        source: 'Online catalogue',
      );
      expect(line, 'AAC · Online catalogue');
      expect(line, isNot(contains('kbps')));
      final known = stream(bitrate: 320000);
      expect(known.qualityLabel, 'AAC · 320 kbps');
      expect(
        qualityBadgeLabel(codec: 'AAC', lossless: false, bitrate: 320000),
        'AAC 320',
      );
    });

    test('catalogue suffix/proxy guess code mein nahi', () {
      final h = src('lib/player/byte_handler.dart');
      expect(
        h,
        contains('bitrate: suffix == null ? null : int.parse(suffix) * 1000'),
      );
      expect(h, contains('bitrate: null, // 5.0.1: proxy'));
      expect(
        h,
        isNot(contains('AudioQuality.high || AudioQuality.lossless => 320000')),
      );
    });

    test('pipeline hardcoded 48k/16-bit guess nahi, unknown = —', () {
      final parts = src('lib/ui/player_parts.dart');
      expect(parts, isNot(contains('info.sampleRate ?? 48000')));
      expect(parts, isNot(contains("('PCM Format', '16-bit PCM')")));
      expect(parts, contains("if (!onAndroid) return '—';"));
      expect(parts, contains("info.sampleRate == null ? '—'"));
      final settings = src('lib/ui/screens/settings_pages.dart');
      expect(settings, isNot(contains('info.sampleRate ?? 48000')));
      expect(settings, isNot(contains("value: '16-bit PCM'")));
    });

    test('tier label Lossless/Best, addon bare atmos badge nahi', () {
      expect(qualityLabel(AudioQuality.lossless), 'Lossless/Best');
      expect(qualityLabel(AudioQuality.high), 'Best');
      expect(const SourceFormat(codec: 'atmos').atmos, isFalse);
      expect(const SourceFormat(codec: 'atmos').badge, isNull);
      expect(const SourceFormat(codec: 'eac3-joc').badge, 'Dolby Atmos');
      expect(const SourceFormat(codec: 'ac-4').badge, 'Dolby Atmos');
      expect(
        const SourceFormat(codec: 'ec-3').badge,
        isNull,
        reason: 'plain E-AC-3 Atmos nahi',
      );
    });
  });
}
