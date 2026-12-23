import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Pure logic exported for unit tests across all platforms.
bool detectIosSafariBrowserMode({
  required String userAgent,
  required bool navigatorStandalone,
  required bool displayModeStandalone,
}) {
  final ua = userAgent.toLowerCase();
  final isIos =
      ua.contains('iphone') || ua.contains('ipad') || ua.contains('ipod');
  if (!isIos) return false;
  if (navigatorStandalone || displayModeStandalone) return false;

  // Exclude third-party iOS browsers (CriOS = Chrome, FxiOS = Firefox, EdgiOS = Edge, OPiOS = Opera)
  final isThirdPartyIosBrowser = ua.contains('crios') ||
      ua.contains('fxios') ||
      ua.contains('edgios') ||
      ua.contains('opios');
  final isSafariEngine = ua.contains('safari') && ua.contains('webkit');
  return isSafariEngine && !isThirdPartyIosBrowser;
}

/// Returns true ONLY when running inside mobile iOS Safari browser mode
/// (not already launched from Home Screen in standalone PWA mode).
bool isMobileIosSafariBrowserMode() {
  try {
    final win = globalContext;
    final nav = win.getProperty<JSObject?>('navigator'.toJS);
    final ua = nav?.getProperty<JSString?>('userAgent'.toJS)?.toDart ?? '';
    final navStandalone =
        nav?.getProperty<JSBoolean?>('standalone'.toJS)?.toDart ?? false;

    var displayStandalone = false;
    final matchMediaFn = win.getProperty<JSFunction?>('matchMedia'.toJS);
    if (matchMediaFn != null) {
      final res = matchMediaFn.callAsFunction(
        win,
        '(display-mode: standalone)'.toJS,
      );
      if (res != null && res.isA<JSObject>()) {
        displayStandalone =
            (res as JSObject).getProperty<JSBoolean?>('matches'.toJS)?.toDart ??
                false;
      }
    }

    return detectIosSafariBrowserMode(
      userAgent: ua,
      navigatorStandalone: navStandalone,
      displayModeStandalone: displayStandalone,
    );
  } catch (_) {
    return false;
  }
}
