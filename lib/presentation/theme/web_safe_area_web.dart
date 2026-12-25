import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Snapshot of CSS safe-area insets & viewport geometry reported by Web host.
typedef WebSafeAreaInsets = ({
  double top,
  double bottom,
  bool isIosStandalone,
  int innerW,
  int innerH,
  int screenH,
});

/// Reads live `env(safe-area-inset-*)` and viewport dimensions via the
/// visibility-hidden DOM probe defined in `web/index.html`.
WebSafeAreaInsets readWebSafeAreaInsets() {
  try {
    final fn =
        globalContext.getProperty<JSFunction?>('__naivesIosSafeAreaInsets'.toJS);
    if (fn == null) {
      return (
        top: 0,
        bottom: 0,
        isIosStandalone: false,
        innerW: 0,
        innerH: 0,
        screenH: 0,
      );
    }
    final res = fn.callAsFunction(globalContext);
    if (res == null || !res.isA<JSObject>()) {
      return (
        top: 0,
        bottom: 0,
        isIosStandalone: false,
        innerW: 0,
        innerH: 0,
        screenH: 0,
      );
    }
    final obj = res as JSObject;
    double readDouble(String key) =>
        obj.getProperty<JSNumber?>(key.toJS)?.toDartDouble ?? 0;
    int readInt(String key) =>
        obj.getProperty<JSNumber?>(key.toJS)?.toDartInt ?? 0;
    final standalone =
        obj.getProperty<JSBoolean?>('standalone'.toJS)?.toDart ?? false;
    return (
      top: readDouble('top'),
      bottom: readDouble('bottom'),
      isIosStandalone: standalone,
      innerW: readInt('innerWidth'),
      innerH: readInt('innerHeight'),
      screenH: readInt('screenHeight'),
    );
  } catch (_) {
    return (
      top: 0,
      bottom: 0,
      isIosStandalone: false,
      innerW: 0,
      innerH: 0,
      screenH: 0,
    );
  }
}
