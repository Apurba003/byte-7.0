// © 2026 Apurba Laskar
// 7.0 DEV team 2 (UI feature restore + smooth animation) audit:
// Audio Lab screen + cards restore aur wired, web dummy gates,
// glass single-toggle trap fix, halke animation defaults.
// Normal sound saaf default — loud/bass/boost sirf Audio Lab se.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/brand.dart';
import 'package:byte/data/settings.dart';
import 'package:byte/ui/glass.dart';
import 'package:byte/ui/motion.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('version 7.0.0+700 hi hai', () {
    expect(Brand.version, '7.0.0');
    expect(src('pubspec.yaml'), contains('version: 7.0.0+700'));
  });

  group('Audio Lab restore + wired', () {
    test('screen maujood, saare pages/features andar', () {
      final lab = src('lib/ui/screens/audio_lab_screen.dart');
      for (final c in [
        'class AudioLabScreen',
        'class LabEqualizerScreen',
        'class LabEffectsScreen',
        'class LabQualityScreen',
        'class LabTransitionScreen',
        'class LabAudioPassScreen',
        'saveProfile',
        'loadProfile',
        'deleteProfile',
        'EqGraph', // parametric graph + nodes
        'autoEq', // headphone correction
        'tiltDb',
        'bassShelf',
        'trebleShelf',
        'reverbOn',
        'crossfeedOn',
        'mono',
        'balance',
        'pitchSemis',
        'preservePitch',
        'autoPreamp',
        'float32', // hi-res 32-bit float
        'spatialStrength',
        'gapless',
        'fadeOnPause',
        'fadeMs',
        'fadeCurve',
      ]) {
        expect(lab, contains(c), reason: c);
      }
      // Caps gate + sach note, dummy toggle nahi.
      expect(lab, contains('caps.note'));
      expect(lab, contains('onAndroid ? (v) => lab.float32 = v : null'));
      expect(lab, contains('Android app only'));
    });

    test('Settings row + search entries + player 3-dots wired', () {
      final ss = src('lib/ui/screens/settings_screen.dart');
      expect(ss, contains("ValueKey('settings-audio-lab')"));
      expect(ss, contains('const AudioLabScreen()'));
      expect(ss, contains('const LabEqualizerScreen()'));
      expect(ss, contains('const LabEffectsScreen()'));
      expect(ss, contains('const LabTransitionScreen()'));
      final pp = src('lib/ui/player_parts.dart');
      expect(pp, contains("ValueKey('player-audiolab')"));
      expect(pp, contains('Open full Audio Lab'));
      expect(pp, contains('lab.loudOn'));
      expect(pp, contains('lab.spatialMode'));
      expect(pp, contains('lab.tiltDb'));
      expect(pp, contains('lab.setCrossfeedSimple'));
      final sp = src('lib/ui/screens/settings_pages.dart');
      expect(sp, contains('const LabEqualizerScreen()'));
      expect(sp, contains('const AudioLabScreen()'));
    });

    test('default sab OFF/neutral — normal sound saaf', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.loudOn, isFalse);
      expect(lab.eqOn, isFalse);
      expect(lab.reverbOn, isFalse);
      expect(lab.crossfeedOn, isFalse);
      expect(lab.spatialOn, isFalse);
      expect(lab.tiltDb, 0);
      expect(lab.bassShelfDb, 0);
      expect(lab.trebleShelfDb, 0);
      expect(lab.float32, isFalse);
      expect(lab.mono, isFalse);
      expect(lab.pitchSemis, 0);
    });
  });

  group('cards restore + wired, credit Apurba Laskar', () {
    test('files + entry points', () {
      for (final f in [
        'card_artwork',
        'card_capture',
        'card_data',
        'card_sheet',
        'home_hero_card',
        'profile_id_card',
        'song_card',
      ]) {
        expect(File('lib/ui/cards/$f.dart').existsSync(), isTrue, reason: f);
        expect(
          src('lib/ui/cards/$f.dart'),
          contains('Apurba Laskar'),
          reason: f,
        );
      }
      expect(
        src('lib/ui/screens/home_screen.dart'),
        contains('HomeHeroSection'),
      );
      expect(src('lib/ui/account_ui.dart'), contains('showProfileIdCard'));
      expect(src('lib/ui/account_ui.dart'), contains('My Byte ID card'));
      expect(src('lib/ui/widgets.dart'), contains('showSongCard'));
      expect(src('lib/ui/widgets.dart'), contains("'Song card'"));
    });
  });

  group('web dummy gates', () {
    test('crossfade slider web par grey + sach note', () {
      final sp = src('lib/ui/screens/settings_pages.dart');
      expect(sp, contains('(automixHere || onWeb) ? null'));
      expect(sp, contains('Web plays one audio element'));
    });

    test('Automix search entry web par nahi, Transition pill gated', () {
      final ss = src('lib/ui/screens/settings_screen.dart');
      expect(ss, contains("'Mix / Crossfade'"));
      expect(ss, contains("'Automix',"));
      final lab = src('lib/ui/screens/audio_lab_screen.dart');
      expect(lab, contains('ignoring: onWeb'));
      expect(lab, contains('enabled: mode == 2 && !onWeb'));
      expect(lab, contains('Web: no overlap'));
    });
  });

  group('smooth animation halki restore', () {
    test('defaults: gradient/glass/dynamic ON, mesh/prog-blur OFF', () {
      final st = Settings();
      expect(st.playerGradient, isTrue);
      expect(st.meshGradient, isFalse);
      expect(st.glassEffects, isTrue);
      expect(st.liquidGlass, isTrue);
      expect(st.dynamicColor, isTrue);
      expect(st.progressiveBlur, isFalse);
      // Dynamic colour Appearance se reachable hai.
      expect(
        src('lib/ui/screens/settings_pages.dart'),
        contains("'Dynamic colour'"),
      );
      // Gradient static wash + once-blurred cover hai.
      final ab = src('lib/ui/art_background.dart');
      expect(ab, contains('BlurredCover'));
      expect(ab, contains('st.meshGradient'));
    });

    test('glass budget capped: mini<=6 header<=5', () {
      expect(GlassBudget.headerSigma, lessThanOrEqualTo(5));
      expect(GlassBudget.maxSigma, lessThanOrEqualTo(8));
      expect(src('lib/ui/shell.dart'), contains('blur: 6'));
    });

    test('glass AND-gate trap fix source mein', () {
      final s = src('lib/data/settings.dart');
      expect(s, contains("if (v && !glassEffects) _set('glass', true)"));
      expect(s, contains("if (!v && liquidGlass) _set('liquid', false)"));
    });

    test('motion visible par halki, stagger cap 6 step 24', () {
      expect(ByteMotion.page.inMilliseconds, 320);
      expect(ByteMotion.player.inMilliseconds, 340);
      expect(ByteMotion.staggerCap, 6);
      expect(ByteMotion.staggerStep.inMilliseconds, 24);
      expect(src('lib/ui/widgets.dart'), contains('scale: 0.975'));
    });

    test('lyrics/seek/mini halke: shadow nahi, 30fps cap, shell pause', () {
      final lv = src('lib/ui/lyrics_view.dart');
      expect(lv, contains('kIsWeb ? 40 : 33'));
      expect(lv, isNot(contains('blurRadius: 12')));
      expect(src('lib/ui/now_playing.dart'), contains('30fps cap'));
      expect(src('lib/ui/shell.dart'), contains('30fps cap'));
      expect(src('lib/ui/shell.dart'), contains('TickerMode'));
      expect(src('lib/ui/now_playing.dart'), contains('isOpen'));
    });

    test('migration stored choice delete nahi karti (7.0)', () {
      final s = src('lib/data/settings.dart');
      final i = s.indexOf("clean700");
      expect(i, greaterThan(0));
      expect(s.substring(i, i + 120), isNot(contains('delete')));
    });
  });
}
