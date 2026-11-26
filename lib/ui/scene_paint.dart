// Paints the scene for one frame. Shared by the stage and the exporter.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/model.dart';

const onionOpacity = [0.35, 0.22, 0.14];

/// Corners of an object's box at [k], before rotation: left, top, right, bottom.
Rect rectOf(SceneObject o, KeyFrame k) => Rect.fromCenter(center: Offset(k.x, k.y), width: o.w * k.sx, height: o.h * k.sy);

Offset rotatePoint(Offset p, Offset c, double deg) {
  final a = deg * math.pi / 180, cs = math.cos(a), sn = math.sin(a);
  final d = p - c;
  return Offset(c.dx + d.dx * cs - d.dy * sn, c.dy + d.dx * sn + d.dy * cs);
}

/// Screen-aligned box around a possibly rotated object.
Rect boxOf(SceneObject o, KeyFrame k) {
  final r = rectOf(o, k);
  if (k.r == 0) return r;
  final c = Offset(k.x, k.y);
  final pts = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft].map((p) => rotatePoint(p, c, k.r)).toList();
  return Rect.fromLTRB(pts.map((p) => p.dx).reduce(math.min), pts.map((p) => p.dy).reduce(math.min), pts.map((p) => p.dx).reduce(math.max), pts.map((p) => p.dy).reduce(math.max));
}

Rect unionOf(Iterable<Rect> rects) => rects.reduce((a, b) => a.expandToInclude(b));

void paintImageObject(Canvas c, ui.Image img, SceneObject o, KeyFrame k, {double opacity = 1}) {
  c.save();
  c.translate(k.x, k.y);
  if (k.r != 0) c.rotate(k.r * math.pi / 180);
  final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
  final dst = Rect.fromCenter(center: Offset.zero, width: o.w * k.sx, height: o.h * k.sy);
  c.drawImageRect(img, src, dst, Paint()
    ..filterQuality = FilterQuality.medium
    ..color = Color.fromRGBO(0, 0, 0, opacity));
  c.restore();
}

void paintFull(Canvas c, ui.Image img, {double opacity = 1}) {
  c.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), const Rect.fromLTWH(0, 0, stageW, stageH),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, opacity));
}

/// Paints frame [f] in stage units (640 x 360). With [aids], adds onion skin.
/// [skipDrawId] leaves out the drawing being edited, which the stage paints itself.
void paintScene(Canvas c, AppState s, int f, {bool aids = false, String? skipDrawId}) {
  c.drawRect(const Rect.fromLTWH(0, 0, stageW, stageH), Paint()..color = const Color(0xFFFFFFFF));
  if (aids && s.onion > 0) {
    for (final o in s.ordered) {
      if (!s.shown(o)) continue;
      if (o.isDraw) {
        final before = sortedKeys(o.frames).where((k) => k < f).toList().reversed.take(s.onion).toList();
        for (final (i, k) in before.indexed) {
          final img = s.image(o.frames[k]!);
          if (img != null) paintFull(c, img, opacity: onionOpacity[i]);
        }
        continue;
      }
      final a = s.asset(o.asset);
      final img = a == null ? null : s.image(a.png);
      if (img == null) continue;
      for (var i = s.onion; i >= 1; i--) {
        if (f - i >= 0) paintImageObject(c, img, o, s.at(o, f - i), opacity: onionOpacity[i - 1]);
      }
    }
  }
  for (final o in s.ordered) {
    if (!s.shown(o)) continue;
    if (o.isDraw) {
      if (o.id == skipDrawId) continue;
      final png = drawnAt(o.frames, f);
      final img = png == null ? null : s.image(png);
      if (img != null) paintFull(c, img);
      continue;
    }
    final a = s.asset(o.asset);
    final img = a == null ? null : s.image(a.png);
    if (img != null) paintImageObject(c, img, o, s.at(o, f));
  }
}
