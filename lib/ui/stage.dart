// The stage: shows the current frame and handles select, move, resize, stretch, rotate, marquee and drawing.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/raster.dart';
import 'common.dart';
import 'scene_paint.dart';

const _drawScale = 2; // drawings are stored at 2x stage size

class StageView extends StatefulWidget {
  final double? zoom; // null fits the space
  const StageView({super.key, this.zoom});
  @override
  State<StageView> createState() => _StageViewState();
}

class _Drag {
  final String kind; // move, marquee, handle id
  final Offset start, center;
  final Map<String, KeyFrame> items;
  bool moved = false;
  Offset now;
  _Drag(this.kind, this.start, this.center, this.items) : now = start;
}

class _StageViewState extends State<StageView> {
  _Drag? _drag;
  Timer? _longPress;
  // Drawing in progress
  List<Offset>? _stroke;
  ui.Image? _frameImage;
  int _frameLoaded = -1;
  String? _frameObj;

  AppState get s => context.app;

  @override
  void dispose() {
    _longPress?.cancel();
    super.dispose();
  }

  Offset _toStage(Offset local, double scale) => local / scale;

  List<SceneObject> get _movable => s.selMovable;

  Rect? _selBox() {
    final list = _movable;
    if (list.isEmpty) return null;
    return unionOf(list.map((o) => boxOf(o, s.at(o, s.cur))));
  }

  /// Handle positions in stage units, kept on the stage even for big objects.
  Map<String, Offset> _handles(Rect b, double scale, bool wide) {
    final hs = 9 / scale;
    Offset c(double x, double y) => Offset(x.clamp(hs, stageW - hs), y.clamp(hs, stageH - hs));
    final mx = b.center.dx, my = b.center.dy;
    return {
      'rot': c(mx, b.top - 28 / scale),
      'se': c(b.right, b.bottom),
      'nw': c(b.left, b.top),
      if (wide) ...{
        'ne': c(b.right, b.top), 'sw': c(b.left, b.bottom),
        'n': c(mx, b.top), 's': c(mx, b.bottom), 'w': c(b.left, my), 'e': c(b.right, my),
      },
    };
  }

  SceneObject? _hit(Offset p) {
    for (final o in s.ordered.reversed) {
      if (o.isDraw || !s.shown(o) || !s.editable(o)) continue;
      final k = s.at(o, s.cur);
      final local = rotatePoint(p, Offset(k.x, k.y), -k.r);
      if (rectOf(o, k).contains(local)) return o;
    }
    return null;
  }

  void _down(PointerDownEvent e, double scale, bool wide) {
    if (e.buttons == kSecondaryMouseButton) return;
    final p = _toStage(e.localPosition, scale);
    if (s.drawing) return _strokeStart(p);
    s.pause();
    final b = _selBox();
    if (b != null) {
      final r = (e.kind == PointerDeviceKind.touch ? 22 : 12) / scale;
      for (final h in _handles(b, scale, wide).entries) {
        if ((h.value - p).distance <= r) {
          _drag = _Drag(h.key, p, b.center, {for (final o in _movable) o.id: s.at(o, s.cur)});
          return;
        }
      }
    }
    final o = _hit(p);
    if (o == null) {
      s.select({});
      _drag = _Drag('marquee', p, p, {});
    } else {
      if (!s.sel.contains(o.id)) {
        final g = s.group;
        s.select(g != null && g.contains(o.id) ? {for (final id in g) if (s.obj(id) case final x? when s.editable(x)) id} : {o.id});
      }
      s.activeLayer = o.layer;
      _drag = _Drag('move', p, p, {for (final m in _movable) m.id: s.at(m, s.cur)});
    }
    if (e.kind == PointerDeviceKind.touch) {
      _longPress = Timer(const Duration(milliseconds: 550), () {
        if (_drag != null && !_drag!.moved) {
          _drag = null;
          _menu(e.position, p);
        }
      });
    }
    setState(() {});
  }

  void _move(PointerMoveEvent e, double scale) {
    final p = _toStage(e.localPosition, scale);
    if (_stroke != null) return setState(() => _stroke!.add(p));
    final d = _drag;
    if (d == null) return;
    if ((p - d.start).distance * scale > 4) _longPress?.cancel();
    d.now = p;
    if (d.kind == 'marquee') {
      final r = Rect.fromPoints(d.start, p);
      s.select({for (final o in s.p.objects) if (!o.isDraw && s.editable(o) && r.contains(Offset(s.at(o, s.cur).x, s.at(o, s.cur).y))) o.id});
      return setState(() {});
    }
    if (!d.moved) {
      if ((p - d.start).distance * scale < 2) return;
      s.checkpoint();
      d.moved = true;
    }
    final c = d.center;
    for (final MapEntry(key: id, value: k0) in d.items.entries) {
      final o = s.obj(id);
      if (o == null) continue;
      final e0 = o.kf[s.cur]?.e;
      KeyFrame next;
      if (d.kind == 'move') {
        next = k0.copyWith(x: k0.x + p.dx - d.start.dx, y: k0.y + p.dy - d.start.dy);
      } else if (d.kind == 'rot') {
        final deg = (math.atan2(p.dy - c.dy, p.dx - c.dx) - math.atan2(d.start.dy - c.dy, d.start.dx - c.dx)) * 180 / math.pi;
        final q = rotatePoint(Offset(k0.x, k0.y), c, deg);
        next = k0.copyWith(x: q.dx, y: q.dy, r: k0.r + deg);
      } else {
        // Corners scale both ways, sides stretch one way, all around the selection's center.
        double ratio(double a, double b) => a / math.max(1, b);
        var fx = 1.0, fy = 1.0;
        if (d.kind.length == 2) fx = fy = ratio((p - c).distance, (d.start - c).distance);
        if (d.kind == 'e' || d.kind == 'w') fx = ratio((p.dx - c.dx).abs(), (d.start.dx - c.dx).abs());
        if (d.kind == 'n' || d.kind == 's') fy = ratio((p.dy - c.dy).abs(), (d.start.dy - c.dy).abs());
        final sx = clampScale(k0.sx * fx), sy = clampScale(k0.sy * fy);
        next = k0.copyWith(x: c.dx + (k0.x - c.dx) * sx / k0.sx, y: c.dy + (k0.y - c.dy) * sy / k0.sy, sx: sx, sy: sy);
      }
      o.kf[s.cur] = next.copyWith(e: e0).rounded();
    }
    s.refresh();
  }

  void _up() {
    _longPress?.cancel();
    if (_stroke != null) {
      _strokeEnd();
      return;
    }
    if (_drag?.moved ?? false) s.changed();
    _drag = null;
    setState(() {});
  }

  // ---------- Drawing frames ----------
  void _syncFrame() {
    final o = s.obj(s.drawId);
    if (o == null || (_frameLoaded == s.cur && _frameObj == o.id)) return;
    _frameLoaded = s.cur;
    _frameObj = o.id;
    final png = o.frames[s.cur];
    _frameImage = png == null ? null : s.image(png);
    if (png != null && _frameImage == null) _frameLoaded = -1; // still decoding; try again next build
  }

  void _strokeStart(Offset p) => setState(() => _stroke = [p, p + const Offset(0.01, 0)]);

  Future<void> _strokeEnd() async {
    final pts = _stroke!;
    _stroke = null;
    final w = (stageW * _drawScale).toInt(), h = (stageH * _drawScale).toInt();
    final img = paintOver(_frameImage, w, h, (c) {
      c.scale(_drawScale.toDouble());
      c.drawPath(_pathOf(pts), _strokePaint(s));
    });
    setState(() => _frameImage = img);
    final png = await encodePng(img);
    s.commitDrawFrame(png, img);
    _frameLoaded = s.cur;
  }

  static Path _pathOf(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final q in pts.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    return path;
  }

  static Paint _strokePaint(AppState s) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = s.drawSize
    ..color = Color(s.drawColor)
    ..blendMode = s.drawTool == 'erase' ? BlendMode.clear : BlendMode.srcOver;

  // ---------- Context menu ----------
  void _menu(Offset global, Offset p) {
    if (s.drawing) return;
    final o = _hit(p);
    if (o == null) {
      showMenuAt(context, global, [
        MenuItem('Draw frames on a new drawing', icon: Icons.edit, action: () {
          s.select({});
          s.startDrawing();
        }),
        MenuItem('Add a tag at this frame', icon: Icons.flag_outlined, action: () => s.addTagAt(s.cur)),
      ]);
      return;
    }
    if (!s.sel.contains(o.id)) s.select({o.id});
    final k = s.at(o, s.cur);
    final others = s.p.layers.where((l) => l.id != o.layer).toList().reversed;
    showMenuAt(context, global, [
      MenuItem('Duplicate', icon: Icons.copy, action: () => s.duplicate(o)),
      MenuItem('Delete', icon: Icons.delete_outline, action: s.deleteSelection),
      const MenuItem.divider(),
      MenuItem('Bring to front', icon: Icons.flip_to_front, action: () => s.toFront(o, true)),
      MenuItem('Send to back', icon: Icons.flip_to_back, action: () => s.toFront(o, false)),
      MenuItem('Reset rotation', icon: Icons.rotate_left, enabled: k.r != 0, action: () => s.setKey(o, s.cur, k.copyWith(r: 0, e: o.kf[s.cur]?.e).rounded())),
      MenuItem('Reset size', icon: Icons.aspect_ratio, enabled: k.sx != 1 || k.sy != 1, action: () => s.setKey(o, s.cur, k.copyWith(sx: 1, sy: 1, e: o.kf[s.cur]?.e).rounded())),
      if (o.kf.containsKey(s.cur) && o.kf.length > 1) MenuItem('Delete the key on this frame', icon: Icons.remove_circle_outline, action: () => s.setKey(o, s.cur, null)),
      if (others.isNotEmpty) ...[
        const MenuItem.divider(),
        const MenuItem.header('Move to layer'),
        for (final l in others) MenuItem(l.name, icon: Icons.layers_outlined, action: () => s.moveToLayer(s.sel, l.id)),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final wide = isWide(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        if (app.drawing) _syncFrame();
        return LayoutBuilder(builder: (context, box) {
          final fit = math.min(box.maxWidth / stageW, box.maxHeight / stageH);
          final scale = widget.zoom ?? fit;
          final stage = SizedBox(
            width: stageW * scale,
            height: stageH * scale,
            child: Listener(
              onPointerDown: (e) => _down(e, scale, wide),
              onPointerMove: (e) => _move(e, scale),
              onPointerUp: (_) => _up(),
              onPointerCancel: (_) => _up(),
              child: GestureDetector(
                onSecondaryTapDown: (d) => _menu(d.globalPosition, _toStage(d.localPosition, scale)),
                child: MouseRegion(
                  cursor: app.drawing ? SystemMouseCursors.precise : SystemMouseCursors.basic,
                  child: CustomPaint(
                    painter: _StagePainter(app, scale, wide, _drag, _stroke, _frameImage, _handles),
                  ),
                ),
              ),
            ),
          );
          final framed = DecoratedBox(
            decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
            child: stage,
          );
          if (widget.zoom == null) return Center(child: framed);
          return Scrollbar(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(24), child: framed))));
        });
      },
    );
  }
}

class _StagePainter extends CustomPainter {
  final AppState s;
  final double scale;
  final bool wide;
  final _Drag? drag;
  final List<Offset>? stroke;
  final ui.Image? frameImage;
  final Map<String, Offset> Function(Rect, double, bool) handles;
  _StagePainter(this.s, this.scale, this.wide, this.drag, this.stroke, this.frameImage, this.handles);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.scale(scale);
    final aids = !s.playing;
    paintScene(canvas, s, s.cur, aids: aids, skipDrawId: s.drawId);
    final blue = Paint()
      ..color = const Color(0xFF378ADD)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale;
    if (s.drawing) {
      if (frameImage != null && stroke == null) paintFull(canvas, frameImage!);
      if (stroke != null) {
        // A layer so the eraser clears only the drawing, not the scene under it.
        final path = _StageViewState._pathOf(stroke!);
        canvas.saveLayer(const Rect.fromLTWH(0, 0, stageW, stageH), Paint());
        if (frameImage != null) paintFull(canvas, frameImage!);
        canvas.drawPath(path, _StageViewState._strokePaint(s));
        canvas.restore();
      }
      return;
    }
    if (!aids) return;
    final movable = s.selMovable;
    for (final o in movable) {
      final step = math.max(1, (s.p.frames / 400).ceil());
      final path = Path();
      for (var f = 0; f < s.p.frames; f += step) {
        final k = s.at(o, f);
        f == 0 ? path.moveTo(k.x, k.y) : path.lineTo(k.x, k.y);
      }
      _dashed(canvas, path, Paint()
        ..color = const Color(0xFF888780)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 / scale);
      final k = s.at(o, s.cur);
      canvas.save();
      canvas.translate(k.x, k.y);
      canvas.rotate(k.r * math.pi / 180);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: o.w * k.sx, height: o.h * k.sy), blue);
      canvas.restore();
    }
    if (s.group != null) {
      final g = [for (final id in s.group!) if (s.obj(id) case final o?) boxOf(o, s.at(o, s.cur))];
      if (g.isNotEmpty) _dashedRect(canvas, unionOf(g).inflate(8), blue);
    }
    if (movable.isNotEmpty) {
      final b = unionOf(movable.map((o) => boxOf(o, s.at(o, s.cur))));
      final hs = handles(b, scale, wide);
      final r = (wide ? 6 : 9) / scale;
      final fill = Paint()..color = const Color(0xFFFFFFFF);
      canvas.drawLine(Offset(hs['rot']!.dx, b.top.clamp(0, stageH)), hs['rot']!, blue);
      for (final MapEntry(key: k, value: p) in hs.entries) {
        if (k == 'rot' || !wide) {
          canvas.drawCircle(p, r, fill);
          canvas.drawCircle(p, r, blue);
        } else {
          final rect = Rect.fromCenter(center: p, width: r * 2, height: r * 2);
          canvas.drawRect(rect, fill);
          canvas.drawRect(rect, blue);
        }
      }
    }
    final d = drag;
    if (d != null && d.kind == 'marquee') {
      final rect = Rect.fromPoints(d.start, d.now);
      canvas.drawRect(rect, Paint()..color = const Color(0x14378ADD));
      _dashedRect(canvas, rect, blue);
    }
  }

  void _dashedRect(Canvas c, Rect r, Paint p) => _dashed(c, Path()..addRect(r), p);

  void _dashed(Canvas c, Path path, Paint p) {
    final dash = 5 / scale, gap = 4 / scale;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += dash + gap) {
        c.drawPath(m.extractPath(d, math.min(d + dash, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
