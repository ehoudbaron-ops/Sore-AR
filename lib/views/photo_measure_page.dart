import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_localizations.dart';
import '../core/theme/app_theme.dart';
import '../core/units/measurement_unit.dart';
import '../models/ar_measurement_models.dart';

/// Éditeur plein écran sans conflit de défilement :
/// l'utilisateur peut déplacer librement chacun des 4 coins ET chacun des 4 côtés
/// pour mesurer l'objet photographié exactement selon ses contours.
class PhotoMeasurePage extends StatefulWidget {
  const PhotoMeasurePage({
    super.key,
    required this.result,
    required this.unit,
    required this.isEnglish,
    required this.onSave,
    required this.onCopied,
  });

  final ObjectDimensionResult result;
  final MeasurementUnit unit;
  final bool isEnglish;
  final Future<void> Function(
    double widthMeters,
    double heightMeters,
    double left,
    double top,
    double right,
    double bottom,
    Uint8List? rawBytes,
  ) onSave;
  final ValueChanged<String> onCopied;

  @override
  State<PhotoMeasurePage> createState() => _PhotoMeasurePageState();
}

class _PhotoMeasurePageState extends State<PhotoMeasurePage> {
  late Offset _tl;
  late Offset _tr;
  late Offset _br;
  late Offset _bl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _resetCorners();
  }

  void _resetCorners() {
    final l = widget.result.left.clamp(0.05, 0.80);
    final t = widget.result.top.clamp(0.05, 0.80);
    final r = widget.result.right.clamp(l + 0.12, 0.95);
    final b = widget.result.bottom.clamp(t + 0.12, 0.95);
    _tl = Offset(l, t);
    _tr = Offset(r, t);
    _br = Offset(r, b);
    _bl = Offset(l, b);
  }

  double _edgeMeters(Offset a, Offset b) {
    final dx = (b.dx - a.dx) * widget.result.visibleWidthMeters;
    final dy = (b.dy - a.dy) * widget.result.visibleHeightMeters;
    return math.sqrt(dx * dx + dy * dy);
  }

  double get _topMeters => _edgeMeters(_tl, _tr);
  double get _bottomMeters => _edgeMeters(_bl, _br);
  double get _leftMeters => _edgeMeters(_tl, _bl);
  double get _rightMeters => _edgeMeters(_tr, _br);

  double get _avgWidthMeters => (_topMeters + _bottomMeters) * 0.5;
  double get _avgHeightMeters => (_leftMeters + _rightMeters) * 0.5;
  double get _diagonalMeters {
    final d1 = _edgeMeters(_tl, _br);
    final d2 = _edgeMeters(_tr, _bl);
    return (d1 + d2) * 0.5;
  }

  Offset _clampPoint(Offset p) =>
      Offset(p.dx.clamp(0.02, 0.98), p.dy.clamp(0.02, 0.98));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final unit = widget.unit;
    final wText = unit.formatMeters(_avgWidthMeters, isEnglish: widget.isEnglish);
    final hText = unit.formatMeters(_avgHeightMeters, isEnglish: widget.isEnglish);
    final dText = unit.formatMeters(_diagonalMeters, isEnglish: widget.isEnglish);
    final summary = '$wText × $hText';

    final topText = unit.formatMeters(_topMeters, isEnglish: widget.isEnglish);
    final bottomText = unit.formatMeters(_bottomMeters, isEnglish: widget.isEnglish);
    final leftText = unit.formatMeters(_leftMeters, isEnglish: widget.isEnglish);
    final rightText = unit.formatMeters(_rightMeters, isEnglish: widget.isEnglish);

    final path = widget.result.imagePath;
    final hasFile = path != null && File(path).existsSync();
    final safeAspect = widget.result.aspectRatio.clamp(0.4, 2.0);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(l10n.detectedObjectTitle),
        actions: [
          IconButton(
            tooltip: l10n.levelResetButton,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(_resetCorners),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              widget.isEnglish
                  ? 'Drag any corner or side freely to match the object'
                  : 'Déplacez librement chaque coin ou côté pour ajuster',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.78),
                fontSize: 12,
              ),
            ),
          ),

          // Zone photo interactive plein espace (aucun scroll ni bottom sheet concurrent)
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: safeAspect,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final boxW = constraints.maxWidth;
                    final boxH = constraints.maxHeight;

                    final topMid = Offset((_tl.dx + _tr.dx) * 0.5, (_tl.dy + _tr.dy) * 0.5);
                    final rightMid = Offset((_tr.dx + _br.dx) * 0.5, (_tr.dy + _br.dy) * 0.5);
                    final bottomMid = Offset((_bl.dx + _br.dx) * 0.5, (_bl.dy + _br.dy) * 0.5);
                    final leftMid = Offset((_tl.dx + _bl.dx) * 0.5, (_tl.dy + _bl.dy) * 0.5);

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasFile)
                          Image.file(File(path), fit: BoxFit.fill)
                        else
                          const ColoredBox(color: Color(0xFF1A1D24)),

                        CustomPaint(
                          painter: _QuadMeasurePainter(
                            tl: _tl,
                            tr: _tr,
                            br: _br,
                            bl: _bl,
                          ),
                        ),

                        // 4 poignées de côtés (avec leur mesure en direct)
                        _SideMeasureHandle(
                          x: topMid.dx * boxW,
                          y: topMid.dy * boxH,
                          label: topText,
                          onDrag: (dx, dy) {
                            setState(() {
                              final delta = Offset(dx / boxW, dy / boxH);
                              _tl = _clampPoint(_tl + delta);
                              _tr = _clampPoint(_tr + delta);
                            });
                          },
                        ),
                        _SideMeasureHandle(
                          x: bottomMid.dx * boxW,
                          y: bottomMid.dy * boxH,
                          label: bottomText,
                          onDrag: (dx, dy) {
                            setState(() {
                              final delta = Offset(dx / boxW, dy / boxH);
                              _bl = _clampPoint(_bl + delta);
                              _br = _clampPoint(_br + delta);
                            });
                          },
                        ),
                        _SideMeasureHandle(
                          x: leftMid.dx * boxW,
                          y: leftMid.dy * boxH,
                          label: leftText,
                          onDrag: (dx, dy) {
                            setState(() {
                              final delta = Offset(dx / boxW, dy / boxH);
                              _tl = _clampPoint(_tl + delta);
                              _bl = _clampPoint(_bl + delta);
                            });
                          },
                        ),
                        _SideMeasureHandle(
                          x: rightMid.dx * boxW,
                          y: rightMid.dy * boxH,
                          label: rightText,
                          onDrag: (dx, dy) {
                            setState(() {
                              final delta = Offset(dx / boxW, dy / boxH);
                              _tr = _clampPoint(_tr + delta);
                              _br = _clampPoint(_br + delta);
                            });
                          },
                        ),

                        // 4 poignées de coins libres (mouvement 2D total sans blocage)
                        _CornerDragHandle(
                          key: const Key('corner_tl'),
                          x: _tl.dx * boxW,
                          y: _tl.dy * boxH,
                          onDrag: (dx, dy) {
                            setState(() {
                              _tl = _clampPoint(_tl + Offset(dx / boxW, dy / boxH));
                            });
                          },
                        ),
                        _CornerDragHandle(
                          key: const Key('corner_tr'),
                          x: _tr.dx * boxW,
                          y: _tr.dy * boxH,
                          onDrag: (dx, dy) {
                            setState(() {
                              _tr = _clampPoint(_tr + Offset(dx / boxW, dy / boxH));
                            });
                          },
                        ),
                        _CornerDragHandle(
                          key: const Key('corner_br'),
                          x: _br.dx * boxW,
                          y: _br.dy * boxH,
                          onDrag: (dx, dy) {
                            setState(() {
                              _br = _clampPoint(_br + Offset(dx / boxW, dy / boxH));
                            });
                          },
                        ),
                        _CornerDragHandle(
                          key: const Key('corner_bl'),
                          x: _bl.dx * boxW,
                          y: _bl.dy * boxH,
                          onDrag: (dx, dy) {
                            setState(() {
                              _bl = _clampPoint(_bl + Offset(dx / boxW, dy / boxH));
                            });
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),

          // Bandeau inférieur récapitulatif et actions
          Container(
            color: const Color(0xFF12141A),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _SummaryMetric(label: l10n.widthLabel, value: wText),
                      _SummaryMetric(label: l10n.heightLabel, value: hText),
                      _SummaryMetric(label: l10n.diagonalLabel, value: dText),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white38),
                          ),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: summary));
                            HapticFeedback.selectionClick();
                            Navigator.of(context).pop();
                            widget.onCopied(summary);
                          },
                          icon: const Icon(Icons.copy_rounded),
                          label: Text(
                            l10n.copyDimensionsButton,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _saving
                              ? null
                              : () async {
                                  setState(() => _saving = true);
                                  Uint8List? bytes;
                                  if (hasFile) {
                                    bytes = await File(path).readAsBytes();
                                  }
                                  final minX = [
                                    _tl.dx,
                                    _tr.dx,
                                    _br.dx,
                                    _bl.dx,
                                  ].reduce(math.min);
                                  final maxX = [
                                    _tl.dx,
                                    _tr.dx,
                                    _br.dx,
                                    _bl.dx,
                                  ].reduce(math.max);
                                  final minY = [
                                    _tl.dy,
                                    _tr.dy,
                                    _br.dy,
                                    _bl.dy,
                                  ].reduce(math.min);
                                  final maxY = [
                                    _tl.dy,
                                    _tr.dy,
                                    _br.dy,
                                    _bl.dy,
                                  ].reduce(math.max);
                                  await widget.onSave(
                                    _avgWidthMeters,
                                    _avgHeightMeters,
                                    minX,
                                    minY,
                                    maxX,
                                    maxY,
                                    bytes,
                                  );
                                  if (context.mounted) {
                                    Navigator.of(context).pop();
                                  }
                                },
                          icon: const Icon(Icons.bookmark_add_outlined),
                          label: Text(
                            l10n.saveToHistoryButton,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _CornerDragHandle extends StatelessWidget {
  const _CornerDragHandle({
    super.key,
    required this.x,
    required this.y,
    required this.onDrag,
  });

  final double x;
  final double y;
  final void Function(double dx, double dy) onDrag;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: x - 26,
      top: y - 26,
      width: 52,
      height: 52,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => onDrag(details.delta.dx, details.delta.dy),
        child: Center(
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.accentAmber,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: const [
                BoxShadow(color: Colors.black87, blurRadius: 5),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideMeasureHandle extends StatelessWidget {
  const _SideMeasureHandle({
    required this.x,
    required this.y,
    required this.label,
    required this.onDrag,
  });

  final double x;
  final double y;
  final String label;
  final void Function(double dx, double dy) onDrag;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: x - 48,
      top: y - 20,
      width: 96,
      height: 40,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => onDrag(details.delta.dx, details.delta.dy),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.accentAmber, width: 1.4),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.accentAmber,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuadMeasurePainter extends CustomPainter {
  const _QuadMeasurePainter({
    required this.tl,
    required this.tr,
    required this.br,
    required this.bl,
  });

  final Offset tl;
  final Offset tr;
  final Offset br;
  final Offset bl;

  @override
  void paint(Canvas canvas, Size size) {
    final p1 = Offset(tl.dx * size.width, tl.dy * size.height);
    final p2 = Offset(tr.dx * size.width, tr.dy * size.height);
    final p3 = Offset(br.dx * size.width, br.dy * size.height);
    final p4 = Offset(bl.dx * size.width, bl.dy * size.height);

    final quad = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..lineTo(p4.dx, p4.dy)
      ..close();

    final outer = Path()..addRect(Offset.zero & size);
    final shaded = Path.combine(PathOperation.difference, outer, quad);
    canvas.drawPath(shaded, Paint()..color = Colors.black.withValues(alpha: 0.35));

    canvas.drawPath(
      quad,
      Paint()
        ..color = AppTheme.accentAmber
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_QuadMeasurePainter oldDelegate) {
    return oldDelegate.tl != tl ||
        oldDelegate.tr != tr ||
        oldDelegate.br != br ||
        oldDelegate.bl != bl;
  }
}
