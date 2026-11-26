// Project data and its JSON format. The format matches the web prototype, so project files move between them.
import 'dart:convert';
import 'dart:typed_data';

import 'logic.dart';

const maxFrames = 100000;
const maxFps = 120;
const bgId = 'bg';
const stageW = 640.0, stageH = 360.0;

final _dataUrl = RegExp(r'^data:image/(png|jpeg|gif|webp);base64,([A-Za-z0-9+/=]+)$');

/// Decodes an image data URL, or returns null if it isn't one we accept.
Uint8List? bytesFromDataUrl(Object? s) {
  if (s is! String) return null;
  final m = _dataUrl.firstMatch(s);
  if (m == null) return null;
  try {
    return base64Decode(m.group(2)!);
  } catch (_) {
    return null;
  }
}

String dataUrl(Uint8List png) => 'data:image/png;base64,${base64Encode(png)}';

class Layer {
  String id, name;
  bool vis, lock;
  Layer({required this.id, required this.name, this.vis = true, this.lock = false});
  Layer copy() => Layer(id: id, name: name, vis: vis, lock: lock);
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'vis': vis, 'lock': lock};
}

class Asset {
  String id, name;
  Uint8List png;
  double w, h;
  Asset({required this.id, required this.name, required this.png, required this.w, required this.h});
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'url': dataUrl(png), 'w': w, 'h': h};
}

/// Something on the stage: a placed asset with keyframes, or a frame-by-frame drawing.
class SceneObject {
  String id, name, layer;
  final bool isDraw;
  // Placed asset
  String? asset;
  double w, h;
  Map<int, KeyFrame> kf;
  // Drawing: PNG per frame at 2x stage size
  Map<int, Uint8List> frames;

  SceneObject.image({required this.id, required this.name, required this.layer, required String this.asset, required this.w, required this.h, required this.kf})
      : isDraw = false,
        frames = {};
  SceneObject.draw({required this.id, required this.name, required this.layer, Map<int, Uint8List>? frames})
      : isDraw = true,
        asset = null,
        w = 0,
        h = 0,
        kf = {},
        frames = frames ?? {};

  /// Copy for undo. Image bytes are shared because they are never changed in place.
  SceneObject copy() => isDraw
      ? SceneObject.draw(id: id, name: name, layer: layer, frames: Map.of(frames))
      : SceneObject.image(id: id, name: name, layer: layer, asset: asset!, w: w, h: h, kf: Map.of(kf));

  Map<int, Object> get keys => isDraw ? frames : kf;

  Map<String, Object?> toJson() => isDraw
      ? {'id': id, 'name': name, 'layer': layer, 'type': 'draw', 'frames': {for (final e in frames.entries) '${e.key}': dataUrl(e.value)}}
      : {
          'id': id, 'name': name, 'layer': layer, 'asset': asset, 'w': w, 'h': h,
          'kf': {for (final e in kf.entries) '${e.key}': {'x': e.value.x, 'y': e.value.y, 'sx': e.value.sx, 'sy': e.value.sy, 'r': e.value.r, if (e.value.e != null) 'e': e.value.e}},
        };
}

class Project {
  int frames, fps;
  String ease;
  List<Asset> assets;
  List<SceneObject> objects;
  List<Tag> tags;
  List<Layer> layers; // index 0 is the bottom

  Project({this.frames = 24, this.fps = 12, this.ease = 'inout', List<Asset>? assets, List<SceneObject>? objects, List<Tag>? tags, List<Layer>? layers})
      : assets = assets ?? [],
        objects = objects ?? [],
        tags = tags ?? [],
        layers = layers ?? [Layer(id: bgId, name: 'Background'), Layer(id: 'l1', name: 'Layer 1')];

  Map<String, Object?> toJson() => {
        'v': 3, 'frames': frames, 'fps': fps, 'ease': ease,
        'assets': [for (final a in assets) a.toJson()],
        'objects': [for (final o in objects) o.toJson()],
        'tags': [for (final t in tags) {'id': t.id, 'frame': t.frame, 'name': t.name, 'end': t.end}],
        'layers': [for (final l in layers) l.toJson()],
      };

  String encode() => jsonEncode(toJson());

  /// Project files come from disk, so every field is checked. Throws [FormatException] on bad input.
  static Project fromJson(Object? p) {
    Never bad() => throw const FormatException('Not an animation project');
    if (p is! Map || p['assets'] is! List || p['objects'] is! List) bad();
    bool isNum(Object? v) => v is num && v.isFinite;
    int clampInt(Object? v, int lo, int hi, int fallback) => v is int && v >= lo && v <= hi ? v : fallback;
    String str(Object? v, String fallback, int max) {
      final s = v is String && v.isNotEmpty ? v : fallback;
      return s.length > max ? s.substring(0, max) : s;
    }

    final frames = clampInt(p['frames'], 1, maxFrames, 24);
    final fps = clampInt(p['fps'], 1, maxFps, 12);
    int? frameKey(Object? f) {
      final n = int.tryParse('$f');
      return n != null && n >= 0 && n < frames ? n : null;
    }

    final layerIds = <String>{};
    final layers = <Layer>[];
    for (final l in (p['layers'] is List ? p['layers'] as List : const [])) {
      if (l is Map && l['id'] is String && layerIds.add(l['id'] as String)) {
        layers.add(Layer(id: l['id'] as String, name: str(l['name'], 'Layer', 30), vis: l['vis'] != false, lock: l['lock'] == true));
      }
    }
    if (layers.isEmpty) {
      layers.add(Layer(id: 'l1', name: 'Layer 1'));
      layerIds.add('l1');
    }

    final assets = <Asset>[];
    for (final a in p['assets'] as List) {
      final bytes = a is Map ? bytesFromDataUrl(a['url']) : null;
      if (a is! Map || a['id'] is! String || bytes == null || !isNum(a['w']) || !isNum(a['h'])) bad();
      assets.add(Asset(id: a['id'] as String, name: str(a['name'], 'Asset', 40), png: bytes, w: (a['w'] as num).toDouble(), h: (a['h'] as num).toDouble()));
    }
    final assetIds = assets.map((a) => a.id).toSet();

    final objects = <SceneObject>[];
    for (final o in p['objects'] as List) {
      if (o is! Map || o['id'] is! String) bad();
      final id = o['id'] as String, name = str(o['name'], 'Object', 40);
      final layer = layerIds.contains(o['layer']) ? o['layer'] as String : layers.last.id;
      if (o['type'] == 'draw') {
        if (o['frames'] is! Map) bad();
        final drawn = <int, Uint8List>{};
        (o['frames'] as Map).forEach((f, url) {
          final n = frameKey(f), bytes = bytesFromDataUrl(url);
          if (n != null && bytes != null) drawn[n] = bytes;
        });
        objects.add(SceneObject.draw(id: id, name: name, layer: layer, frames: drawn));
        continue;
      }
      if (!assetIds.contains(o['asset']) || !isNum(o['w']) || !isNum(o['h']) || o['kf'] is! Map) bad();
      final kf = <int, KeyFrame>{};
      (o['kf'] as Map).forEach((f, v) {
        final n = frameKey(f);
        if (n == null || v is! Map || !isNum(v['x']) || !isNum(v['y'])) return;
        double d(Object? x, double fb) => isNum(x) ? (x as num).toDouble() : fb;
        final s = d(v['s'], 1); // older projects stored one scale for both axes
        kf[n] = KeyFrame(
          x: d(v['x'], 0), y: d(v['y'], 0),
          sx: clampScale(d(v['sx'], s)), sy: clampScale(d(v['sy'], s)), r: d(v['r'], 0),
          e: easings.containsKey(v['e']) ? v['e'] as String : null,
        );
      });
      if (kf.isEmpty) bad();
      objects.add(SceneObject.image(id: id, name: name, layer: layer, asset: o['asset'] as String, w: (o['w'] as num).toDouble(), h: (o['h'] as num).toDouble(), kf: kf));
    }

    final used = <int>{};
    final tags = <Tag>[];
    for (final t in (p['tags'] is List ? p['tags'] as List : const [])) {
      if (t is Map && t['id'] is String && t['frame'] is int && (t['frame'] as int) >= 0 && (t['frame'] as int) < frames && used.add(t['frame'] as int)) {
        tags.add(Tag(id: t['id'] as String, frame: t['frame'] as int, name: str(t['name'], 'Part', 30), end: t['end'] is String ? t['end'] as String : 'next'));
      }
    }
    final tagIds = tags.map((t) => t.id).toSet();
    for (final t in tags) {
      if (!const ['next', 'loop', 'stop'].contains(t.end) && !tagIds.contains(t.end)) t.end = 'next';
    }
    return Project(frames: frames, fps: fps, ease: easeName(p['ease'] as String?), assets: assets, objects: objects, tags: tags, layers: layers);
  }

  static Project decode(String s) => fromJson(jsonDecode(s));
}
