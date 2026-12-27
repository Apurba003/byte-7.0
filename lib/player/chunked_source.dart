// just_audio's stream source API is marked experimental; the version is pinned.
// ignore_for_file: experimental_member_use
import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';

/// Plays a YouTube stream by fetching it in bounded pieces.
///
/// The server paces an open-ended download to about playback speed, so a
/// single long request has no slack: one hiccup on mobile data and the
/// player runs dry halfway through the song. Asking for the file a piece at a
/// time (each piece arrives at full speed) keeps a buffer ahead, and a piece
/// that fails on the network is simply asked for again. An HTTP refusal (403,
/// an expired link) is passed on so the player fetches a fresh link.
class ChunkedHttpSource extends StreamAudioSource {
  final Uri url;
  final int length;
  final String mime;
  final String? userAgent;

  /// Bytes per request.
  final int chunk;

  /// Tries per piece on network errors.
  final int tries;

  /// Opens connections (tests swap it). Null = shared client.
  final HttpClient Function()? clientFactory;

  /// 5.0.1: sab chunked source ek hi HttpClient share karte hain —
  /// pehle har source/piece-run naya client = naya TLS handshake
  /// gaane ki shuruaat par. Shared client kabhi force-close nahi
  /// hota; cancel par sirf woh ek request abort hoti hai.
  static HttpClient? _shared;
  static HttpClient get sharedClient => _shared ??= HttpClient()..connectionTimeout = const Duration(seconds: 7);

  ChunkedHttpSource(
    this.url, {
    required this.length,
    required this.mime,
    this.userAgent,
    this.chunk = 1 << 18, // 256 KB piece (pehla piece 64 KB, neeche dekho)
    // 5.0.1: retry 6 -> 2 (kul 3 attempt). Dead link par 6 retry
    // x timeout gaane ko minute bhar atka deta tha; 2 retry ke
    // baad fresh link recovery jaldi aati hai. Drop-resume phir
    // bhi do baar sambhalta hai.
    this.tries = 2,
    HttpClient Function()? client,
    super.tag,
  }) : clientFactory = client;

  String get _contentType {
    final i = mime.indexOf(';');
    return (i < 0 ? mime : mime.substring(0, i)).trim();
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final from = (start ?? 0).clamp(0, length);
    final to = (end ?? length).clamp(from, length);
    return StreamAudioResponse(
      rangeRequestsSupported: true,
      sourceLength: start != null || end != null ? length : null,
      contentLength: to - from,
      offset: start != null ? from : null,
      contentType: _contentType,
      stream: pieces(from, to),
    );
  }

  /// The bytes [from]..[to] (exclusive), fetched piece by piece.
  /// 5.0.1 (ruk-ruk): piece ke bytes aate hi player ko jaate hain
  /// (32 KB slices), poora piece complete hone ka wait nahi.
  /// 7.0: 2-piece prefetch pipeline — buffer-ahead kam ho toh agla
  /// piece current ke saath-saath memory mein aata hai, taaki piece
  /// boundary par request latency se buffer dry na ho. Buffer
  /// bhara ho toh prefetch nahi (bandwidth competition nahi).
  /// 7.0: 200 (range ignore) par poora recovery reload nahi —
  /// wahi response plain stream ki tarah chalti hai: pehle ke
  /// bytes skip, baaki seedha player ko. Sirf asal audio 200 par;
  /// error page (html) refusal hi rahega.
  /// 7.0: healthy chalne par (8 piece ke baad) piece bada (2x) —
  /// boundary requests kam, buffer naram bharta hai.
  Stream<List<int>> pieces(int from, int to) {
    final ownClient = clientFactory != null;
    final http = ownClient ? (clientFactory!()..connectionTimeout = const Duration(seconds: 7)) : sharedClient;
    var cancelled = false;
    final inFlight = <HttpClientRequest>{};
    var buffered = 0;
    late StreamController<List<int>> ctl;

    Future<void> emit(List<int> data) async {
      var off = 0;
      while (off < data.length && !cancelled) {
        // Consumer se ek piece se zyada aage mat bhago
        // (memory/bandwidth); player buffer bhara ho toh rukho.
        while (buffered > chunk && !cancelled) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        if (cancelled) return;
        final end = (off + 32768).clamp(off, data.length);
        final slice = data.sublist(off, end);
        buffered += slice.length;
        ctl.add(slice);
        off = end;
      }
    }

    /// Ek piece [at]..[last] laao; [collect] ho toh bytes memory
    /// mein (prefetch), warna seedha player ko. Network error par
    /// wahi se dobara jaha tak ja chuka hai (gap/repeat nahi).
    /// Kitne bytes diye, woh return. Refusal upar.
    /// 200 plain mode mein [plainTo] tak ka saara hissa ek hi
    /// response se aata hai aur return usi hisaab se hota hai.
    Future<int> fetchPiece(
      int at,
      int last, {
      List<int>? collect,
      int? plainTo,
      void Function()? onFirstBytes,
    }) async {
      var firstBytesDone = false;
      void firstBytes() {
        if (firstBytesDone) return;
        firstBytesDone = true;
        onFirstBytes?.call();
      }
      var delivered = 0;
      var attempt = 0;
      while (true) {
        attempt++;
        HttpClientRequest? req;
        try {
          req = await http.getUrl(url);
          inFlight.add(req);
          if (cancelled) {
            try {
              req.abort();
            } catch (_) {}
            return delivered;
          }
          if (userAgent != null) req.headers.set(HttpHeaders.userAgentHeader, userAgent!);
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=${at + delivered}-$last');
          final res = await req.close().timeout(const Duration(seconds: 8));
          if (res.statusCode == 200) {
            // 7.0 plain-URI fallback bina recovery reload ke.
            final type = res.headers.contentType?.mimeType ?? '';
            final audioLike =
                type.startsWith('audio/') ||
                type == 'application/octet-stream' ||
                type.isEmpty;
            if (!audioLike || collect != null) {
              // Error page, ya prefetch collect mein poori file
              // memory mein nahi kheenchna: caller plain mode
              // mein dobara maangega / refusal jayega.
              unawaited(res.listen((_) {}, onError: (_) {}).cancel());
              throw StreamRefused(res.statusCode);
            }
            final endAt = plainTo ?? (last + 1);
            var skip = at + delivered; // file ke shuru se itna chhodo
            var gotThisTry = 0;
            await for (final data in res.timeout(const Duration(seconds: 7))) {
              if (cancelled) return delivered;
              var chunkData = data;
              if (skip > 0) {
                if (chunkData.length <= skip) {
                  skip -= chunkData.length;
                  continue;
                }
                chunkData = chunkData.sublist(skip);
                skip = 0;
              }
              final room = endAt - (at + delivered);
              if (room <= 0) break;
              final take = chunkData.length > room
                  ? chunkData.sublist(0, room)
                  : chunkData;
              delivered += take.length;
              gotThisTry += take.length;
              firstBytes();
              await emit(take);
              if (cancelled) return delivered;
              if (at + delivered >= endAt) break;
            }
            if (gotThisTry == 0 && delivered == 0) {
              throw const SocketException('empty piece');
            }
            return delivered;
          }
          if (res.statusCode != 206) {
            unawaited(res.listen((_) {}, onError: (_) {}).cancel());
            throw StreamRefused(res.statusCode);
          }
          var gotThisTry = 0;
          await for (final data in res.timeout(const Duration(seconds: 7))) {
            if (cancelled) return delivered;
            final room = last + 1 - (at + delivered);
            if (room <= 0) break;
            final take = data.length > room ? data.sublist(0, room) : data;
            delivered += take.length;
            gotThisTry += take.length;
            firstBytes();
            if (collect != null) {
              collect.addAll(take);
            } else {
              await emit(take);
            }
            if (cancelled) return delivered;
          }
          if (gotThisTry == 0 && delivered == 0) throw const SocketException('empty piece');
          return delivered;
        } on StreamRefused {
          rethrow;
        } catch (_) {
          if (cancelled) return delivered;
          if (attempt > tries) rethrow; // tries = retries, pehla attempt alag
          await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
        } finally {
          if (req != null) inFlight.remove(req);
        }
      }
    }

    Future<void> produce() async {
      try {
        var at = from;
        var pieceIndex = 0;
        Future<List<int>>? prefetched;
        var prefetchedAt = -1;
        int sizeFor(int index) {
          if (index == 0 && chunk > 65536) return 65536;
          // Healthy: 8 piece saaf chale toh piece 2x bada.
          return index >= 8 ? chunk * 2 : chunk;
        }

        while (at < to && !cancelled) {
          final size = sizeFor(pieceIndex);
          final last = (at + size).clamp(at, to) - 1;
          // Current piece PEHLE shuru karo (pehla sound usi se
          // aayega), phir agla prefetch — ulta karne par prefetch
          // ki request current se pehle nikal jaati thi.
          // Prefetch current ke pehle bytes ke baad hi shuru ho:
          // current refusal/dead ho toh agle piece ki request
          // bekaar na jaye (fresh link recovery jaldi aaye).
          final firstBytes = Completer<void>();
          void noteFirst() {
            if (!firstBytes.isCompleted) firstBytes.complete();
          }

          final Future<int> currentFetch;
          if (prefetched != null && prefetchedAt == at) {
            final ready = prefetched;
            prefetched = null;
            currentFetch = () async {
              final bag = await ready;
              if (bag.isNotEmpty) {
                noteFirst();
                await emit(bag);
                return bag.length;
              }
              // Prefetch fail/200 tha: aam fetch (plain fallback samet).
              return fetchPiece(
                at,
                last,
                plainTo: to,
                onFirstBytes: noteFirst,
              );
            }();
          } else {
            prefetched = null;
            currentFetch = fetchPiece(
              at,
              last,
              plainTo: to,
              onFirstBytes: noteFirst,
            );
          }
          // 2-piece pipeline: buffer-ahead kam ho toh agla piece
          // current ke saath-saath memory mein aata rahe.
          Future<List<int>>? nextPrefetch;
          var nextAt = -1;
          final afterThis = last + 1;
          if (afterThis < to && buffered <= chunk) {
            nextAt = afterThis;
            final nSize = sizeFor(pieceIndex + 1);
            final nLast = (afterThis + nSize).clamp(afterThis, to) - 1;
            final bag = <int>[];
            nextPrefetch = () async {
              await firstBytes.future;
              if (cancelled) return bag;
              final n = await fetchPiece(afterThis, nLast, collect: bag);
              if (n <= 0) throw const SocketException('empty piece');
              return bag;
            }();
            // Prefetch fail ho toh produce wahi piece aam tareeke
            // se laayega; unhandled error na bane isliye yahi pakdo.
            nextPrefetch = nextPrefetch.catchError((Object _) => <int>[]);
          }
          final n = await currentFetch;
          if (cancelled) return;
          if (n <= 0) throw const SocketException('empty piece');
          at += n;
          pieceIndex++;
          // Plain mode (200) mein n poora baaki hissa ho sakta hai;
          // prefetch tab bekaar hai, use chhod do.
          if (at < to && nextPrefetch != null && nextAt == at) {
            prefetched = nextPrefetch;
            prefetchedAt = nextAt;
          }
        }
        if (!cancelled) await ctl.close();
      } catch (e, st) {
        if (!cancelled) ctl.addError(e, st);
        if (!cancelled) await ctl.close();
      } finally {
        inFlight.clear();
        if (ownClient) http.close(force: true);
      }
    }

    ctl = StreamController<List<int>>(
      onListen: () => unawaited(produce()),
      onCancel: () {
        cancelled = true;
        // Orphan cancel: chalti requests (prefetch samet) abort,
        // shared client zinda rahe (dusre gaane usi par hain).
        for (final r in inFlight.toList()) {
          try {
            r.abort();
          } catch (_) {}
        }
        if (ownClient) http.close(force: true);
      },
    );
    // Consumer jitna padhe, buffered utna ghate — prefetch gate isi se.
    return ctl.stream.map((d) {
      buffered -= d.length;
      return d;
    });
  }
}

/// The server refused the link (403 / 410 …): it needs a fresh one.
class StreamRefused implements Exception {
  final int status;
  const StreamRefused(this.status);
  @override
  String toString() => 'Response code: $status';
}

/// 4.0.2: catalogue link ki asal length (range probe bytes=0-0) —
/// catalogue pehla source hai sab platform par, par pehle plain URI
/// bajta tha: ek lambi request, net hiccup = ruk-ruk, koi piece
/// retry nahi. Length mile toh wahi link ChunkedHttpSource se
/// bajta hai (YouTube backup jaisa). Fail ho toh null — plain URI
/// fallback, gaana kabhi probe ki wajah se nahi rukta.
Future<int?> probeContentLength(Uri url,
    {String? userAgent, Duration timeout = const Duration(seconds: 6)}) async {
  final http = ChunkedHttpSource.sharedClient;
  HttpClientRequest? req0;
  // 5.0.1: kul deadline [timeout] hai (first-play bounded probe
  // <=1.5 s). Pehle har stage 6 s tha aur caller ka .timeout sirf
  // wait chhodta tha — probe request background mein bajte gaane
  // se bandwidth ladti rehti thi. Ab deadline par finally abort.
  final sw = Stopwatch()..start();
  Duration left() {
    final r = timeout - sw.elapsed;
    return r.isNegative ? Duration.zero : r;
  }

  try {
    final req = await http.getUrl(url).timeout(left());
    req0 = req;
    if (userAgent != null) req.headers.set(HttpHeaders.userAgentHeader, userAgent);
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
    final res = await req.close().timeout(left());
    final cr = res.headers.value(HttpHeaders.contentRangeHeader);
    // 4.0.3: sirf 206 accepted. 200 aaye toh drain NAHI — poori file
    // kheench kar probe karna hi ruk-ruk tha; abort karke plain URI
    // fallback (finally mein force close).
    if (res.statusCode != 206) {
      unawaited(res.listen((_) {}, onError: (_) {}).cancel());
      return null;
    }
    unawaited(res.listen((_) {}, onError: (_) {}).cancel());
    if (cr != null) {
      final m = RegExp(r'/(\d+)$').firstMatch(cr.trim());
      if (m != null) return int.parse(m.group(1)!);
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    try {
      req0?.abort();
    } catch (_) {}
  }
}
