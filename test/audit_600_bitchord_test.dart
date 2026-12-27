// © 2026 Apurba Laskar
// 6.0 Bitchord-only clean build audit: heavy glass/animation aur
// Audio Lab/cards layer hati, Bitchord features asal mein maujood,
// normal sound saaf (koi pre-boost nahi), stutter guards lage hue.
// Original implementation hi hai — kisi aur app ka code/assets nahi.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/brand.dart';
import 'package:byte/core/quality_info.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/data/settings.dart';
import 'package:byte/ui/glass.dart';
import 'package:byte/ui/motion.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('6.0 version + credit + logo', () {
    test('version 7.0.0+700, credit Apurba Laskar, logo same', () {
      expect(Brand.version, '7.0.0');
      expect(Brand.appName, 'Byte');
      expect(Brand.owner, 'Apurba Laskar');
      expect(Brand.copyright, contains('Apurba Laskar'));
      expect(src('pubspec.yaml'), contains('version: 7.0.0+700'));
      expect(File('lib/ui/logo.dart').existsSync(), isTrue);
      expect(File('assets/icons/default.png').existsSync(), isTrue);
    });
  });

  group('clean defaults (fresh Settings, koi Hive nahi)', () {
    test('halki animation default ON, sound saaf, ceiling high', () {
      final st = Settings();
      // 7.0: glass/gradient/dynamic default ON lekin budget capped;
      // heavy progressive/lyrics blur + mesh band.
      expect(st.glassEffects, isTrue);
      expect(st.liquidGlass, isTrue);
      expect(st.progressiveBlur, isFalse);
      expect(st.blurLyrics, isFalse);
      expect(st.playerGradient, isTrue);
      expect(st.dynamicColor, isTrue);
      expect(st.meshGradient, isFalse);
      expect(st.animatedCover, isFalse);
      // Normal sound: loudness normalization + prefer-lossless OFF,
      // mid-song upgrade OFF (earned cap agle gaane se).
      expect(st.normalizeVolume, isFalse);
      expect(st.preferLossless, isFalse);
      expect(st.qualityUpgrade, isFalse);
      expect(st.eqEnabled, isFalse);
      expect(st.dolbyAtmos, isFalse);
      expect(st.bitPerfect, isFalse);
      // Per-network ceiling high (AAC 320 sach), lossless khud chuno.
      expect(st.wifiQuality, AudioQuality.high);
      expect(st.mobileQuality, AudioQuality.high);
      expect(st.downloadQuality, AudioQuality.high);
      // Mix maujood, Simple crossfade default (Smart analysis band).
      expect(st.automix, isTrue);
      expect(st.automixSmart, isFalse);
    });

    test('AudioLab fresh: loud/spatial/bass sab OFF, limiter band', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.loudOn, isFalse);
      expect(lab.spatialOn, isFalse);
      expect(lab.loudBassDb, 0);
      expect(lab.eqOn, isFalse);
      expect(lab.reverbOn, isFalse);
      expect(lab.crossfeedOn, isFalse);
      expect(lab.tiltDb, 0);
      expect(lab.bassShelfDb, 0);
      final c = lab.nativeConfig();
      expect(c['inputGain'], 0, reason: 'koi pre-boost nahi');
      expect(c['limiterOn'], isFalse, reason: 'limiter sirf user on kare tab');
    });

    test('clean600 migration: purana stored ON neutral ho jaye', () {
      final lab = AudioLab()
        ..openForTest({
          'ldOn': true,
          'ldBoost': 7.0,
          'spMode': 2,
          'eqOn': true,
          'rvOn': true,
          'xfOn': true,
          'tilt': 3.0,
          'bassShelf': 4.0,
          'trebleShelf': -2.0,
          'f32': true,
          'clean501': true,
          'preamp': 6.0,
          'autoPre': false,
          'mono': true,
          'bal': -0.4,
          'semis': -2.0,
        });
      expect(lab.loudOn, isFalse, reason: 'UI hati, ON atka na rahe');
      expect(lab.spatialOn, isFalse);
      expect(lab.eqOn, isFalse);
      expect(lab.reverbOn, isFalse);
      expect(lab.crossfeedOn, isFalse);
      expect(lab.tiltDb, 0);
      expect(lab.bassShelfDb, 0);
      // Manual preamp/mono/balance/pitch bhi bina UI ke atke na rahein.
      expect(lab.manualPreampOn, isFalse);
      expect(lab.effectivePreamp, 0);
      expect(lab.mono, isFalse);
      expect(lab.balance, 0);
      expect(lab.pitchSemis, 0);
      expect(lab.nativeConfig()['limiterOn'], isFalse);
      expect(lab.nativeConfig()['inputGain'], 0);
      // Migration ne "explicit" nahi banaya: spatial chhua hi nahi gaya,
      // partySound clean OFF saaf bhejta hai.
      expect(lab.spatialExplicit, isFalse);
      expect(lab.partySound()['ldOn'], isFalse);
      expect(lab.partySound()['spMode'], 0);
      expect(lab.debugAll['clean600'], isTrue);
      // Settings migration wiring source mein hai.
      final s = src('lib/data/settings.dart');
      expect(s, contains("clean600"));
      expect(s, contains("AudioQuality.high.index"));
    });
  });

  group('Audio Lab + cards restore (7.0)', () {
    test('screen/files maujood, entry points wired', () {
      expect(File('lib/ui/screens/audio_lab_screen.dart').existsSync(), isTrue);
      expect(Directory('lib/ui/cards').existsSync(), isTrue);
      expect(
        src('lib/ui/screens/settings_screen.dart'),
        contains('AudioLabScreen'),
      );
      expect(src('lib/ui/player_parts.dart'), contains('AudioLabScreen'));
      expect(
        src('lib/ui/screens/home_screen.dart'),
        contains('HomeHeroSection'),
      );
      expect(src('lib/ui/account_ui.dart'), contains('showProfileIdCard'));
      expect(src('lib/ui/widgets.dart'), contains('showSongCard'));
      // Classic equalizer asal mein bacha hai (Settings se khulta hai).
      expect(
        src('lib/ui/screens/settings_pages.dart'),
        contains('class EqualizerScreen'),
      );
      expect(
        src('lib/ui/screens/settings_screen.dart'),
        contains('const EqualizerScreen()'),
      );
    });

    test('glass budget halka, motion chhoti transform/opacity', () {
      expect(GlassBudget.maxSigma, lessThanOrEqualTo(8));
      expect(GlassBudget.headerSigma, lessThanOrEqualTo(5));
      expect(ByteMotion.page.inMilliseconds, 320);
      expect(ByteMotion.player.inMilliseconds, 340);
      expect(ByteMotion.staggerCap, 6);
    });
  });

  group('Bitchord features maujood (dummy nahi)', () {
    test('Home/Search/Library/Playlists/Liked/Downloads/History', () {
      final shell = src('lib/ui/shell.dart');
      for (final t in ['Home', 'Library', 'Search']) {
        expect(shell, contains("'$t'"), reason: t);
      }
      final lib = src('lib/ui/screens/library_screen.dart');
      for (final t in ['Downloads', 'Playlists', 'Liked Songs', 'History']) {
        expect(lib, contains(t), reason: t);
      }
      expect(File('lib/ui/screens/search_screen.dart').existsSync(), isTrue);
      expect(File('lib/ui/screens/playlist_screen.dart').existsSync(), isTrue);
    });

    test('player queue/shuffle/repeat/seek + Mix + output sheet + lyrics', () {
      final h = src('lib/player/byte_handler.dart');
      for (final t in ['shuffle', 'repeat', 'seek']) {
        expect(h.toLowerCase(), contains(t), reason: t);
      }
      expect(File('lib/player/queue.dart').existsSync(), isTrue);
      final pp = src('lib/ui/player_parts.dart');
      expect(pp, contains('_PlayerMix'), reason: 'Mix gaane ke side');
      expect(pp, contains('showOutputSheet'), reason: 'audio-output sheet');
      expect(pp, contains('Audio output & quality'));
      expect(File('lib/ui/lyrics_view.dart').existsSync(), isTrue);
      expect(File('lib/automix/automix_service.dart').existsSync(), isTrue);
      expect(File('lib/player/crossfade.dart').existsSync(), isTrue);
      // Account/liked sync toda nahi.
      expect(File('lib/data/cloud_sync.dart').existsSync(), isTrue);
      expect(File('lib/data/account.dart').existsSync(), isTrue);
      expect(
        src('lib/ui/screens/settings_screen.dart'),
        contains('Byte account & sync'),
      );
    });

    test('sach label: AAC 320 lossless nahi, Atmos sirf asal codec', () {
      expect(
        qualityBadgeLabel(codec: 'aac', lossless: false, bitrate: 320000),
        'AAC 320',
      );
      expect(qualityBadgeLabel(codec: 'flac', lossless: true), 'FLAC Lossless');
      expect(
        nerdStatsLine(codec: 'aac', lossless: false, bitrate: 320000),
        isNot(contains('Lossless')),
      );
      expect(
        nerdStatsLine(codec: 'eac3', lossless: false, atmos: false),
        isNot(contains('Atmos')),
      );
      expect(
        tierForStream(bitrate: 320000, lossless: false),
        AudioQuality.high,
      );
      expect(
        tierForStream(bitrate: 160000, lossless: false),
        AudioQuality.normal,
      );
    });
  });

  group('stutter guards', () {
    test('bada buffer, adaptive normal start, web single element', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('minBufferDuration: Duration(seconds: 120)'));
      expect(h, contains('maxBufferDuration: Duration(minutes: 5)'));
      expect(
        h,
        contains('_cap ??= AudioQuality.normal'),
        reason: 'adaptive normal (160) start, earn baad mein',
      );
      expect(
        h,
        contains('_idle = kIsWeb ? _cur : make()'),
        reason: 'web single audio element',
      );
      expect(
        h,
        contains('if (kIsWeb || webLockMode) return;'),
        reason: 'web mid-song switch kabhi nahi',
      );
      expect(
        h,
        contains('_preloadHealthy'),
        reason: 'preload/background sirf buffer healthy par',
      );
      expect(h, contains('webCachedUrl'), reason: 'catalogue cache race skip');
    });

    test('mid-song upgrade policy: band matlab band, buffer gate', () {
      AudioQuality? decide({bool enabled = true, int buffer = 120000}) =>
          QualityUpgradePolicy.decide(
            enabled: enabled,
            ceiling: AudioQuality.high,
            earnedCap: AudioQuality.high,
            currentBitrate: 160000,
            currentLossless: false,
            streamed: true,
            playing: true,
            buffering: false,
            playedMs: 60000,
            bufferAheadMs: buffer,
            remainingMs: 180000,
            rebufferEpisodes: 0,
            alreadyTried: false,
            cooldown: false,
          );
      expect(
        decide(enabled: false),
        isNull,
        reason: 'default OFF = switch nahi',
      );
      expect(decide(buffer: 10000), isNull, reason: 'buffer kam = switch nahi');
      expect(decide(), AudioQuality.high, reason: 'sab gate pass tabhi');
    });
  });
}
