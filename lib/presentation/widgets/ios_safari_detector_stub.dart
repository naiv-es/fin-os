/// Pure UA + standalone heuristic shared across VM unit tests and Web runtime.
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

  final isThirdPartyIosBrowser = ua.contains('crios') ||
      ua.contains('fxios') ||
      ua.contains('edgios') ||
      ua.contains('opios');
  final isSafariEngine = ua.contains('safari') && ua.contains('webkit');
  return isSafariEngine && !isThirdPartyIosBrowser;
}

/// Non-web stub: never shows the iOS Safari PWA install banner on native Android/iOS/VM.
bool isMobileIosSafariBrowserMode() => false;
