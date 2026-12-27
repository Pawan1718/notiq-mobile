import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Generates a small, private avatar for foreground messaging notifications.
/// No contacts/images are fetched and nothing is stored on disk.
class InboxNotificationAvatar {
  const InboxNotificationAvatar._();

  static String initials(String name) {
    final words = name.trim().split(RegExp(r'\\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    return words.take(2).map((w) => String.fromCharCode(w.runes.first)).join().toUpperCase();
  }

  static Future<Uint8List?> render(String name) async {
    const size = 96;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const center = Offset(size / 2, size / 2);

    canvas.drawCircle(center, size / 2,
        Paint()..color = const Color(0xFF286A70));
    final painter = TextPainter(
      text: TextSpan(
        text: initials(name),
        style: const TextStyle(
          fontSize: 38,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
    painter.layout(maxWidth: size.toDouble());
    painter.paint(canvas,
        Offset((size - painter.width) / 2, (size - painter.height) / 2));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(size, size);
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        return png?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
      painter.dispose();
    }
  }
}
