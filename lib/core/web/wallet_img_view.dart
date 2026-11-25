// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';

final Set<String> _registeredViewTypes = {};

/// Renders a remote image (including SVG) through an HTML <img> element.
///
/// On the web, network loaders like `Image.network` / `SvgPicture.network`
/// use XHR/fetch, which are blocked by CORS when the image host does not send
/// `Access-Control-Allow-Origin`. Plain <img> tags are NOT subject to CORS
/// for display, so this is the reliable way to show third-party logos.
Widget webWalletImage(String url, {required String fallbackText}) {
  final viewType = 'wallet-img-$url';
  if (!_registeredViewTypes.contains(viewType)) {
    _registeredViewTypes.add(viewType);
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      final img = html.ImageElement()
        ..src = url
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'cover'
        ..style.display = 'block';
      img.onError.listen((_) {
        // Replace with a letter fallback when the image cannot be displayed.
        final parent = img.parent;
        img.style.display = 'none';
        if (parent == null) return;
        final fb = html.DivElement()
          ..text = fallbackText
          ..style.display = 'flex'
          ..style.alignItems = 'center'
          ..style.justifyContent = 'center'
          ..style.width = '100%'
          ..style.height = '100%'
          ..style.background = '#2A2E39'
          ..style.color = '#ffffff'
          ..style.fontWeight = '800'
          ..style.fontSize = '16px';
        parent.append(fb);
      });
      return img;
    });
  }
  return ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox(
      width: 40,
      height: 40,
      child: HtmlElementView(viewType: viewType),
    ),
  );
}
