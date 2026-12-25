/// Snapshot of CSS safe-area insets & viewport geometry reported by Web host.
typedef WebSafeAreaInsets = ({
  double top,
  double bottom,
  bool isIosStandalone,
  int innerW,
  int innerH,
  int screenH,
});

/// Non-web stub returning zero overrides.
WebSafeAreaInsets readWebSafeAreaInsets() => (
      top: 0,
      bottom: 0,
      isIosStandalone: false,
      innerW: 0,
      innerH: 0,
      screenH: 0,
    );
