// Asset maker: layered drawing of any size, tools, undo/redo, draft autosave, saving to the asset library.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/raster.dart';
import '../core/storage.dart';

const minCanvas = 16, maxCanvas = 4096;

class MLayer {
  final int id;
  String name;
  bool vis = true;
  double op = 1;
  ui.Image img;
  MLayer(this.id, this.name, this.img);
}

sealed class _Step {}

class _Pixels extends _Step {
  final MLayer layer;
  final ui.Image img;
  _Pixels(this.layer, this.img);
}

class _Added extends _Step {
  final MLayer layer;
  _Added(this.layer);
}

class _Removed extends _Step {
  final MLayer layer;
  final int index;
  _Removed(this.layer, this.index);
}

class MakerState extends ChangeNotifier {
  final AppState app;
  MakerState(this.app);

  int w = 512, h = 512;
  final List<MLayer> layers = [];
  MLayer? cur;
  int _count = 0;
  String? editing;
  String tool = 'brush';
  int color = 0xFF2C2C2A;
  double size = 10; // screen pixels
  bool filled = true, mirror = false;
  ui.Image? reference;
  double refOpacity = 0.35;

  final List<_Step> _hist = [], _redo = [];
  Timer? _draftTimer;

  Asset? get editingAsset => app.asset(editing);

  // ---------- Layers ----------
  MLayer addLayer([String? name, ui.Image? img]) {
    _count++;
    final l = MLayer(_count, name ?? 'Layer $_count', img ?? blankImage(w, h));
    layers.insert(cur == null ? layers.length : layers.indexOf(cur!) + 1, l);
    cur = l;
    return l;
  }

  void newLayer() {
    _remember(_Added(addLayer()));
    _changed();
  }

  void duplicateLayer() {
    final s = cur!;
    final l = addLayer('${s.name.length > 20 ? s.name.substring(0, 20) : s.name} copy', s.img)..op = s.op;
    _remember(_Added(l));
    _changed();
  }

  void deleteLayer() {
    if (layers.length < 2) return app.toast('Keep at least one layer');
    final i = layers.indexOf(cur!);
    _remember(_Removed(cur!, i));
    layers.removeAt(i);
    cur = layers[(i - 1).clamp(0, layers.length - 1)];
    _changed();
  }

  void select(MLayer l) {
    cur = l;
    notifyListeners();
  }

  void moveLayer(int d) {
    final i = layers.indexOf(cur!), j = i + d;
    if (j < 0 || j >= layers.length) return;
    layers.insert(j, layers.removeAt(i));
    _changed();
  }

  /// Reorder from list positions shown top-first.
  void reorder(int oldTop, int newTop) {
    final n = layers.length;
    final l = layers.removeAt(n - 1 - oldTop);
    layers.insert((n - 1 - newTop).clamp(0, layers.length), l);
    _changed();
  }

  void setLayer(MLayer l, {String? name, bool? vis, double? op}) {
    if (name != null) l.name = name;
    if (vis != null) l.vis = vis;
    if (op != null) l.op = op;
    _changed();
  }

  // ---------- Undo ----------
  void _remember(_Step s) {
    _hist.add(s);
    if (_hist.length > 40) _hist.removeAt(0);
    _redo.clear();
  }

  _Step? _apply(_Step s) {
    switch (s) {
      case _Pixels(:final layer, :final img):
        final before = layer.img;
        layer.img = img;
        if (layers.contains(layer)) cur = layer;
        return _Pixels(layer, before);
      case _Added(:final layer):
        final i = layers.indexOf(layer);
        if (i < 0 || layers.length < 2) return null;
        layers.removeAt(i);
        if (cur == layer) cur = layers[(i - 1).clamp(0, layers.length - 1)];
        return _Removed(layer, i);
      case _Removed(:final layer, :final index):
        layers.insert(index.clamp(0, layers.length), layer);
        cur = layer;
        return _Added(layer);
    }
  }

  void _step(List<_Step> from, List<_Step> to) {
    if (from.isEmpty) return;
    final inverse = _apply(from.removeLast());
    if (inverse != null) to.add(inverse);
    _changed();
  }

  void undo() => _step(_hist, _redo);
  void redo() => _step(_redo, _hist);

  // ---------- Drawing ----------
  void _setPixels(MLayer l, ui.Image img) {
    _remember(_Pixels(l, l.img));
    l.img = img;
    _changed();
  }

  Offset mirrored(Offset p) => Offset(w - p.dx, p.dy);

  Paint strokePaint(double px) => Paint()
    ..style = (tool == 'rect' || tool == 'ell') && filled ? PaintingStyle.fill : PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = px
    ..color = Color(color)
    ..blendMode = tool == 'erase' ? BlendMode.clear : BlendMode.srcOver;

  /// The shape or stroke for [pts] in canvas pixels, mirrored too when that's on.
  Path pathFor(List<Offset> pts) {
    Path one(List<Offset> q) {
      final a = q.first, b = q.last;
      switch (tool) {
        case 'line':
          return Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo(b.dx, b.dy);
        case 'rect':
          return Path()..addRect(Rect.fromPoints(a, b));
        case 'ell':
          return Path()..addOval(Rect.fromPoints(a, b));
        default:
          final p = Path()..moveTo(a.dx, a.dy);
          for (final x in q.skip(1)) {
            p.lineTo(x.dx, x.dy);
          }
          return p;
      }
    }

    final path = one(pts);
    if (mirror) path.addPath(one(pts.map(mirrored).toList()), Offset.zero);
    return path;
  }

  void commitStroke(List<Offset> pts, double px) {
    final l = cur!;
    if (!l.vis) return app.toast('This layer is hidden. Show it to draw on it.');
    _setPixels(l, paintOver(l.img, w, h, (c) => c.drawPath(pathFor(pts), strokePaint(px))));
  }

  Future<void> fillAt(Offset p) async {
    final l = cur!;
    if (!l.vis) return app.toast('This layer is hidden. Show it to draw on it.');
    final rgba = await rgbaOf(l.img);
    final c = Color(color);
    final r = (c.r * 255).round(), g = (c.g * 255).round(), b = (c.b * 255).round();
    var changed = floodFill(rgba, w, h, p.dx.floor(), p.dy.floor(), r, g, b);
    if (mirror) changed = floodFill(rgba, w, h, mirrored(p).dx.floor(), p.dy.floor(), r, g, b) || changed;
    if (changed) _setPixels(l, await imageFromRgba(rgba, w, h));
  }

  ui.Image composite() => paintOver(null, w, h, (c) {
        for (final l in layers) {
          if (l.vis) c.drawImage(l.img, Offset.zero, Paint()..color = Color.fromRGBO(0, 0, 0, l.op));
        }
      });

  Future<void> pickColorAt(Offset p) async {
    final rgba = await rgbaOf(composite());
    final x = p.dx.floor(), y = p.dy.floor();
    if (x < 0 || y < 0 || x >= w || y >= h) return;
    final i = (y * w + x) * 4;
    if (rgba[i + 3] == 0) return;
    color = 0xFF000000 | (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
    tool = 'brush';
    notifyListeners();
  }

  void clearLayer() => _setPixels(cur!, blankImage(w, h));

  void flipLayer() {
    final l = cur!;
    _setPixels(l, paintOver(null, w, h, (c) {
      c.translate(w.toDouble(), 0);
      c.scale(-1, 1);
      c.drawImage(l.img, Offset.zero, Paint());
    }));
  }

  /// Changes the canvas size, keeping the drawing centered.
  void setSize(int nw, int nh) {
    final dx = ((nw - w) / 2).roundToDouble(), dy = ((nh - h) / 2).roundToDouble();
    for (final l in layers) {
      l.img = paintOver(null, nw, nh, (c) => c.drawImage(l.img, Offset(dx, dy), Paint()));
    }
    w = nw;
    h = nh;
    _hist.clear();
    _redo.clear(); // old snapshots have the old size
    _changed();
  }

  void setTool(String t) {
    tool = t;
    notifyListeners();
  }

  void set({int? color, double? size, bool? filled, bool? mirror, double? refOpacity}) {
    if (color != null) this.color = color;
    if (size != null) this.size = size;
    if (filled != null) this.filled = filled;
    if (mirror != null) this.mirror = mirror;
    if (refOpacity != null) this.refOpacity = refOpacity;
    notifyListeners();
  }

  Future<void> setReference(Uint8List? bytes) async {
    reference = bytes == null ? null : await decodeImage(bytes);
    notifyListeners();
  }

  // ---------- Assets ----------
  Future<bool> isEmpty() async => alphaBounds(await rgbaOf(composite()), w, h) == null;

  void reset({int? width, int? height, List<String> names = const ['Sketch', 'Color']}) {
    w = width ?? w;
    h = height ?? h;
    layers.clear();
    _hist.clear();
    _redo.clear();
    cur = null;
    _count = 0;
    editing = null;
    for (final n in names) {
      addLayer(n);
    }
    _changed();
  }

  Future<void> openAsLayer(Asset a) async {
    final img = await decodeImage(a.png);
    final k = [1.0, w / img.width, h / img.height].reduce((x, y) => x < y ? x : y);
    final dw = img.width * k, dh = img.height * k;
    final l = addLayer(a.name.length > 20 ? a.name.substring(0, 20) : a.name, paintOver(null, w, h, (c) {
      c.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), Rect.fromLTWH((w - dw) / 2, (h - dh) / 2, dw, dh), Paint());
    }));
    _remember(_Added(l));
    _changed();
  }

  Future<void> edit(Asset a) async {
    reset(width: a.w.round().clamp(minCanvas, maxCanvas), height: a.h.round().clamp(minCanvas, maxCanvas), names: const []);
    final img = await decodeImage(a.png);
    addLayer('Drawing', paintOver(null, w, h, (c) => c.drawImage(img, Offset.zero, Paint())));
    editing = a.id;
    _changed();
  }

  Future<({Uint8List png, int w, int h})?> _trimmed() async {
    final comp = composite();
    final b = alphaBounds(await rgbaOf(comp), w, h);
    if (b == null) return null;
    final out = paintOver(null, b.w, b.h, (c) => c.drawImage(comp, Offset(-b.x.toDouble(), -b.y.toDouble()), Paint()));
    return (png: await encodePng(out), w: b.w, h: b.h);
  }

  Future<void> save({bool asNew = false}) async {
    final t = await _trimmed();
    if (t == null) return app.toast('Draw something first');
    final a = asNew ? null : editingAsset;
    if (a == null) {
      final n = Asset(id: uid(), name: 'Asset ${app.p.assets.length + 1}', png: t.png, w: t.w.toDouble(), h: t.h.toDouble());
      app.p.assets.add(n);
      editing = n.id;
      app.changed();
      app.toast('Asset saved');
    } else {
      // Keep placed copies at the same pixel scale when the asset's size changes.
      for (final o in app.p.objects.where((o) => o.asset == a.id)) {
        o.w *= t.w / a.w;
        o.h *= t.h / a.h;
      }
      a
        ..png = t.png
        ..w = t.w.toDouble()
        ..h = t.h.toDouble();
      app.changed();
      app.toast('"${a.name}" updated');
    }
    _changed();
  }

  // ---------- Draft ----------
  void _changed() {
    notifyListeners();
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 1200), () async {
      final draft = {
        'w': w, 'h': h, 'editing': editing, 'cur': cur == null ? 0 : layers.indexOf(cur!),
        'layers': [for (final l in layers) {'name': l.name, 'vis': l.vis, 'op': l.op, 'url': dataUrl(await encodePng(l.img))}],
      };
      await writeAppFile('draft.json', jsonEncode(draft)).catchError((Object _) => app.toast("Couldn't save your drawing"));
    });
  }

  Future<void> init() async {
    try {
      final s = await readAppFile('draft.json');
      final d = s == null ? null : jsonDecode(s);
      if (d is Map && d['layers'] is List && (d['layers'] as List).isNotEmpty) {
        w = d['w'] is int ? (d['w'] as int).clamp(minCanvas, maxCanvas) : 512;
        h = d['h'] is int ? (d['h'] as int).clamp(minCanvas, maxCanvas) : 512;
        editing = d['editing'] is String ? d['editing'] as String : null;
        for (final l in d['layers'] as List) {
          if (l is! Map) continue;
          final bytes = bytesFromDataUrl(l['url']);
          final img = bytes == null ? null : await decodeImage(bytes);
          final layer = addLayer(l['name'] is String ? l['name'] as String : null, img == null ? null : paintOver(null, w, h, (c) => c.drawImage(img, Offset.zero, Paint())));
          layer.vis = l['vis'] != false;
          layer.op = l['op'] is num ? (l['op'] as num).toDouble().clamp(0, 1) : 1;
        }
        final ci = d['cur'] is int ? d['cur'] as int : 0;
        cur = layers[ci.clamp(0, layers.length - 1)];
        notifyListeners();
        return;
      }
    } catch (_) {
      // A broken draft just means starting fresh.
    }
    reset();
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    super.dispose();
  }
}
