import 'package:flutter/services.dart';

import '../../domain/idr_formatters.dart';

/// Live typing Indonesian dot-separated Rupiah formatter (`1250000` -> `1.250.000`).
class IdrThousandsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = IdrFormatters.formatLiveInput(newValue.text);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Live typing signed Indonesian dot-separated Rupiah formatter (`-1250000` -> `-1.250.000`).
class SignedIdrThousandsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = IdrFormatters.formatSignedLiveInput(newValue.text);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
