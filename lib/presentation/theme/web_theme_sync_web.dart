import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Keeps the HTML/PWA shell background, `color-scheme`, `<meta name="theme-color">`,
/// and iOS standalone status-bar sampling strip synchronized with the in-app
/// Sumi Dark / Washi Light theme.
void syncWebTheme(bool isDark) {
  try {
    final fn = globalContext.getProperty<JSFunction?>('__naivesSetWebTheme'.toJS);
    fn?.callAsFunction(globalContext, isDark.toJS);
  } catch (_) {
    // Non-fatal: ignore if running in a custom web host without index.html hook.
  }
}
