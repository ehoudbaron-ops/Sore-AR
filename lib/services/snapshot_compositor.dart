import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import '../core/units/measurement_unit.dart';
import '../models/ar_measurement_models.dart';

/// Compose une image PNG annotée combinant la capture AR native et
/// les étiquettes de mesure Sore/AR (segments + total).
class SnapshotCompositor {
  SnapshotCompositor._();

  static Future<Uint8List> composeAnnotatedPng({
    required Uint8List? rawCameraPng,
    required List<SegmentLabel> segments,
    required MeasurementUnit unit,
    required bool isEnglish,
    required String title,
  }) async {
    ui.Image? bgImage;
    if (rawCameraPng != null && rawCameraPng.isNotEmpty) {
      bgImage = await _decodeImage(rawCameraPng);
    }

    final width = bgImage?.width.toDouble() ?? 1080.0;
    final height = bgImage?.height.toDouble() ?? 1920.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

    if (bgImage != null) {
      canvas.drawImage(bgImage, Offset.zero, Paint());
    } else {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, width, height),
        Paint()..color = const Color(0xFF14161B),
      );
    }

    final scale = (width / 400.0).clamp(1.0, 3.5);

    // Étiquettes des segments positionnées sur la capture
    for (final segment in segments) {
      if (!segment.midpoint.isVisible) continue;
      final label = unit.formatMeters(segment.distanceMeters, isEnglish: isEnglish);
      final cx = (segment.midpoint.x * width).clamp(80.0, width - 80.0);
      final cy = (segment.midpoint.y * height).clamp(100.0, height - 160.0);
      _drawPill(
        canvas: canvas,
        center: Offset(cx, cy),
        text: label,
        scale: scale,
        backgroundColor: Colors.black.withValues(alpha: 0.80),
        textColor: Colors.white,
      );
    }

    // Cartouche récapitulatif en bas de l'image
    final totalMeters = segments.fold<double>(
      0.0,
      (sum, s) => sum + s.distanceMeters,
    );
    final totalText =
        '${isEnglish ? "Total" : "Total"} : ${unit.formatMeters(totalMeters, isEnglish: isEnglish)}';
    final bannerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        20 * scale,
        height - 76 * scale,
        width - 40 * scale,
        56 * scale,
      ),
      Radius.circular(14 * scale),
    );
    canvas.drawRRect(
      bannerRect,
      Paint()..color = Colors.black.withValues(alpha: 0.78),
    );

    _drawText(
      canvas: canvas,
      text: 'Sore/AR • $title',
      offset: Offset(34 * scale, height - 66 * scale),
      fontSize: 13 * scale,
      color: AppTheme.accentAmber,
      fontWeight: FontWeight.w700,
    );
    _drawText(
      canvas: canvas,
      text: totalText,
      offset: Offset(34 * scale, height - 44 * scale),
      fontSize: 15 * scale,
      color: Colors.white,
      fontWeight: FontWeight.w700,
    );

    final picture = recorder.endRecording();
    final finalImage = await picture.toImage(width.toInt(), height.toInt());
    final byteData =
        await finalImage.toByteData(format: ui.ImageByteFormat.png);
    finalImage.dispose();
    bgImage?.dispose();

    return byteData?.buffer.asUint8List() ?? Uint8List(0);
  }

  static Future<ui.Image?> _decodeImage(Uint8List bytes) async {
    try {
      final completer = Completer<ui.Image>();
      ui.decodeImageFromList(bytes, completer.complete);
      return await completer.future;
    } catch (_) {
      return null;
    }
  }

  static void _drawPill({
    required Canvas canvas,
    required Offset center,
    required String text,
    required double scale,
    required Color backgroundColor,
    required Color textColor,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: textColor,
          fontSize: 14 * scale,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final padX = 12 * scale;
    final padY = 6 * scale;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: tp.width + padX * 2,
        height: tp.height + padY * 2,
      ),
      Radius.circular(18 * scale),
    );
    canvas.drawRRect(rect, Paint()..color = backgroundColor);
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  static void _drawText({
    required Canvas canvas,
    required String text,
    required Offset offset,
    required double fontSize,
    required Color color,
    required FontWeight fontWeight,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '...',
    )..layout(maxWidth: 900);
    tp.paint(canvas, offset);
  }
}
