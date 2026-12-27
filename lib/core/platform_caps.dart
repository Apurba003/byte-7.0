// © 2026 Apurba Laskar
import 'package:flutter/foundation.dart';

/// Tests flip this to check what the browser version shows.
@visibleForTesting
bool debugPretendWeb = false;

/// True in the browser version of Byte. Rows for things a browser can't do
/// (downloads, a music folder on the phone, USB DAC, lock screen, cast) hide.
bool get onWeb => kIsWeb || debugPretendWeb;

/// True only in the Android app (not an Android browser): bit-perfect /
/// USB DAC / 32-bit float output toggles asal mein sirf yahi lagte hain,
/// baaki jagah woh grey + sach note ke saath dikhte hain (5.0.1).
bool get onAndroid => !onWeb && defaultTargetPlatform == TargetPlatform.android;
