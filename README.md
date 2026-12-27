# Byte 7.0

Byte by Apurba Laskar — Bitchord A-Z feature build (original implementation, no copied code/assets): Home/Search/Library/Playlists/Liked/Downloads/History, player with queue/shuffle/repeat/seek, Mix (Off/Smart/Simple), audio-output sheet beside the playing song, synced lyrics, classic equalizer, Audio Lab loudness/bass/boost (default OFF), account sync across Android, iPhone web and Windows. Naam Byte, credit Apurba Laskar, logo wahi purana. Gaana bina ruke smooth sabse pehle: normal sound saaf (koi pre-boost nahi; loud/bass/boost sirf Audio Lab / output sheet se on karo tab), adaptive quality normal (160) se shuru hokar stable play par earn hoti hai, web/iPhone par start normal par pin rehta hai jab tak tum khud quality na badlo.

Music app for Android (phone + tablet), iPhone, Windows, macOS and Linux, built with Flutter.
© 2026 Apurba Laskar. All rights reserved.

- YouTube Music catalogue (home, search, charts, new releases, albums, artists, playlists)
- Background playback with notification, queue, shuffle/repeat, gapless, crossfade 0–12 s, speed, sleep timer
- Synced lyrics (LRCLIB) with word fill, plain-lyrics fallback
- Library: likes, playlists, history, downloads (tagged with cover art), songs on the device
- Optional YouTube Music sign-in with playlist sync, several accounts
- Playlist import from Spotify (also logged-in: private playlists + Liked Songs, with your own Client ID), Apple Music, YouTube, JioSaavn, Gaana, Amazon Music, SoundCloud, Deezer, pasted lists and CSV/TXT
- Listen together (Supabase Realtime; run Byte-supabase-setup.sql once), with reconnect
- 10-band equalizer (Android: system effect; iPhone: ios/Runner/ByteEQ.m audio tap)
- Scrobbling to ListenBrainz / Last.fm; playing from your own WebDAV server (Nextcloud, NAS)
- Automix (1.2): songs are decoded on the phone (Android MediaCodec / iPhone AVAssetReader) and analysed in Dart
  (lib/automix: tempo, beat grid, loudness, real start/end); two-deck beat-matched blends with bass swap and a small tempo match
- Look (1.2.1): the "b)" logo (lib/ui/logo.dart draws it), brand colours in ByteColors (lib/ui/style.dart), 15 app icons (lib/ui/app_icons.dart; Android activity-alias Logo<Name>, iPhone AppIcon-<Name> sets)
- Personal DJ (1.2): sessions from your own history and likes plus YouTube Music radio/search (lib/dj), spoken by the phone's own text-to-speech

## Build

    flutter pub get
    flutter analyze && flutter test
    # Android release (needs your signing key — see android/key.properties.example)
    BYTE_KEY_PROPERTIES=/path/to/key.properties flutter build apk --release --split-per-abi \
        --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/symbols
    # Windows: .github/workflows/build-windows.yml (push par, tag windows-v7.0.0).
    # macOS / Linux / iPhone (unsigned): .github/workflows/desktop.yml (manual-only)
    flutter build linux --release   # needs clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev

Desktop notes: on Windows and Linux songs play through packages/byte_desktop_audio (Byte's own
backend on media_kit / libmpv; Linux needs `sudo apt install libmpv2`). The window opens at
1280×820 (minimum 900×600), so the wide layout is used.

`flutter test test_shots/shots_test.dart` renders screenshots with live data (needs internet); `test_shots/v12_shots_test.dart` does the 1.2 screens and `test_shots/v121_shots_test.dart` the 1.2.1 look.
`dart run tool/analyze_pcm.dart file.raw` (mono s16le 11025 Hz) prints Automix's analysis; `tool/render_mix.dart` renders a planned blend to WAV.
`test_e2e/` (needs a local Supabase) and `test_live/` (live services) are run on demand, not by `flutter test`.

Web (iPhone): https://apurba003.github.io/byte-7.0/ — same Byte account sync and Spotify-style Byte Connect (second phone controls the playing device silently). Web build uses `--base-href /byte-7.0/` (see .github/workflows/pages.yml).

Web download sach: web par Download gaane ki file browser ke Downloads mein save karta hai; woh Byte ke andar offline library record nahi banta (browser web app ko phone jaisi file library nahi deta), isliye web par downloaded gaana Byte ke Downloads page se offline nahi bajta. Android/Windows par download Byte library mein save hota hai aur offline bajta hai.

Audio (7.0): clean normal sound by default — loudness, spatial, bass, normalization aur limiter sab default OFF; loud/bass/boost sirf Audio Lab / audio-output sheet se user on kare tabhi lagta hai. Mix (Off/Smart/Simple + mix styles) aur audio-output sheet (quality, stats-for-nerds, bit-perfect, Atmos/spatial) bajte gaane ke side mein hai — original implementation, no copied code. Adaptive quality: start normal (160 kbps), do stable gaano + buffer-ahead saboot par ek notch earn (native/Wi-Fi par), stall par cap neeche aur session-bhar earn band; web/iPhone par earn band aur start normal pin hai jab tak manual quality switch na ho, taaki gaana ruke nahi. Labels honest hain: online catalogue lossy hai (AAC up to 320 kbps, YouTube ~256 kbps) — use kabhi "Lossless" nahi kaha jata; "Lossless" sirf asal lossless codec (FLAC/ALAC/WAV, local file/addon/apna server) par, "Dolby Atmos" sirf asal Atmos stream (E-AC-3 JOC / AC-4) par; spatial Byte ka apna widening effect hai, Atmos nahi. Prefer-lossless on ho toh addon/catalogue ranking mein asal lossless pehle chuna jata hai, par adaptive start bitrate phir bhi normal hi rehta hai taaki ruk-ruk na ho.

Credit: Apurba Laskar (@Apurba003).

Third-party open-source licences are listed in the app under Settings → About → Licenses.
