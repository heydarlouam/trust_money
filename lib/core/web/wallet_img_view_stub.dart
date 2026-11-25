import 'package:flutter/widgets.dart';

/// Non-web placeholder for [webWalletImage]. Only used when compiling for
/// platforms other than the web (where CORS does not apply).
Widget webWalletImage(String url, {required String fallbackText}) {
  return const SizedBox.shrink();
}
