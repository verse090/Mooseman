// App state: the project plus everything the editor needs (frame, selection, playback, undo, autosave).
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'logic.dart';
import 'model.dart';
import 'raster.dart';
import 'storage.dart';

final _rand = math.Random();
String uid() => List.generate(12, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[_rand.nextInt(36)]).join();

class _Snapshot {
  final List<SceneObject> objects;
  final List<Tag> tags;
  final List<Layer> layers;
  _Snapshot(Project p)
      : objects = [for (final o in p.objects) o.copy()],
        tags = [for (final t in p.tags) t.copy()],
        layers = [for (final l in p.layers) l.copy()];
  void restore(Project p) {
    p.objects = [for (final o in objects) o.copy()];
    p.tags = [for (final t in tags) t.copy()];
    p.layers = [for (final l in layers) l.copy()];
  }
}

class AppState extends ChangeNotifier {
  Project p = Project();
  String view = 'anim'; // 'anim' or 'assets'
  bool libOpen = false;
  int cur = 0;
  int onion = 1;
  Set<String> sel = {};
  Set<String>? group;
  String? selTag;
  String? _activeLayer;
  Timer? _timer;
  bool paused = false;
  bool get playing => _timer != null;

  // Drawing frames
  String drawTool = 'brush'; // or 'erase'
  int drawColor = 0xFF2C2C2A;
  double drawSize = 4;
  String? drawId;
  bool get drawing => drawId != null;
  final List<(int, Uint8List?)> _drawHist = [], _drawRedo = [];

  Object? clip; // a copied KeyFrame or drawn frame
  String? message;
  int messageId = 0;

  final List<_Snapshot> _undo = [], _redo = [];
  Timer? _saveTimer;

  // ---------- Images ----------
  final _images = Expando<ui.Image>();
  final _pending = Expando<bool>();

  /// Decoded image for [bytes], or null while it decodes (listeners are notified when ready).
  ui.Image? image(Uint8List bytes) {
    final i = _images[bytes];
    if (i != null) return i;
    if (_pending[bytes] != true) {
      _pending[bytes] = true;
      decodeImage(bytes).then((v) {
        _images[bytes] = v;
        notifyListeners();
      }).catchError((Object _) {});
    }
    return null;
  }

  void putImage(Uint8List bytes, ui.Image image) => _images[bytes] = image;

  // ---------- Lookups ----------
  Asset? asset(String? id) => p.assets.where((a) => a.id == id).firstOrNull;
  SceneObject? obj(String? id) => p.objects.where((o) => o.id == id).firstOrNull;
  Layer? layer(String? id) => p.layers.where((l) => l.id == id).firstOrNull;
  Tag? tag(String? id) => p.tags.where((t) => t.id == id).firstOrNull;
  bool shown(SceneObject o) => layer(o.layer)?.vis ?? true;
  bool editable(SceneObject o) {
    final l = layer(o.layer);
    return l != null && l.vis && !l.lock;
  }

  List<SceneObject> get ordered => [for (final l in p.layers) ...p.objects.where((o) => o.layer == l.id)];
  List<SceneObject> get selMovable => [for (final id in sel) if (obj(id) case final o? when !o.isDraw) o];
  KeyFrame at(SceneObject o, num f) => posAt(o.kf, f, p.ease);
  String get activeLayer {
    if (layer(_activeLayer) == null) _activeLayer = p.layers.last.id;
    return _activeLayer!;
  }

  set activeLayer(String id) {
    _activeLayer = id;
    notifyListeners();
  }

  // ---------- Housekeeping ----------
  void toast(String m) {
    message = m;
    messageId++;
    notifyListeners();
  }

  void refresh() {
    cur = cur.clamp(0, p.frames - 1);
    sel = {for (final id in sel) if (obj(id) case final o? when editable(o)) id};
    if (group != null && !group!.every((id) => obj(id) != null)) group = null;
    if (selTag != null && tag(selTag) == null) selTag = null;
    if (drawing && obj(drawId) == null) exitDraw();
    notifyListeners();
  }

  /// Marks the project changed: redraw, and autosave shortly after.
  void changed() {
    refresh();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), () {
      writeAppFile('project.json', p.encode()).catchError((Object _) => toast("Couldn't autosave your project"));
    });
  }

  Future<void> load() async {
    try {
      final s = await readAppFile('project.json');
      if (s != null) p = Project.decode(s);
    } catch (_) {
      toast("Couldn't load your last project");
    }
    reset();
  }

  void setProject(Project np) {
    p = np;
    _undo.clear();
    _redo.clear();
    reset();
    changed();
  }

  void reset() {
    stop();
    exitDraw();
    cur = 0;
    sel = {};
    group = null;
    selTag = null;
    _activeLayer = null;
    refresh();
  }

  // ---------- Undo ----------
  void checkpoint() {
    _undo.add(_Snapshot(p));
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  void clearHistory() {
    _undo.clear();
    _redo.clear();
  }

  void undo() {
    if (drawing) return _drawStep(_drawHist, _drawRedo);
    if (_undo.isEmpty) return;
    _redo.add(_Snapshot(p));
    _undo.removeLast().restore(p);
    changed();
  }

  void redo() {
    if (drawing) return _drawStep(_drawRedo, _drawHist);
    if (_redo.isEmpty) return;
    _undo.add(_Snapshot(p));
    _redo.removeLast().restore(p);
    changed();
  }

  // ---------- Playback ----------
  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ p.fps), (_) {
      final n = nextFrame(cur, p.frames, p.tags);
      if (n < 0) {
        stop();
      } else {
        cur = n;
      }
      notifyListeners();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    paused = false;
  }

  void pause() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    paused = true;
    notifyListeners();
  }

  /// Play always restarts; pausing keeps the spot for [resume].
  void playOrPause() {
    if (playing) return pause();
    exitDraw();
    cur = 0;
    paused = false;
    _start();
    notifyListeners();
  }

  void resume() {
    exitDraw();
    paused = false;
    _start();
    notifyListeners();
  }

  void goTo(int f) {
    pause();
    cur = ((f % p.frames) + p.frames) % p.frames;
    notifyListeners();
  }

  // ---------- Assets and objects ----------
  String _ensureBackground() {
    if (layer(bgId) == null) p.layers.insert(0, Layer(id: bgId, name: 'Background'));
    return bgId;
  }

  void addToScene(Asset a, {bool background = false}) {
    pause();
    exitDraw();
    checkpoint();
    final layerId = background ? _ensureBackground() : activeLayer;
    final k = background ? math.max(stageW / a.w, stageH / a.h) : math.min(1.0, 160 / math.max(a.w, a.h));
    final o = SceneObject.image(id: uid(), name: a.name, layer: layerId, asset: a.id, w: (a.w * k).roundToDouble(), h: (a.h * k).roundToDouble(), kf: {cur: const KeyFrame(x: stageW / 2, y: stageH / 2)});
    p.objects.add(o);
    _activeLayer = layerId;
    final l = layer(layerId)!;
    if (!l.vis || l.lock) toast('Added to "${l.name}". Show and unlock that layer to move it.');
    sel = {o.id};
    changed();
  }

  Future<Asset?> importImage(Uint8List bytes, String fileName) async {
    try {
      final n = await normalizeImport(bytes);
      final dot = fileName.lastIndexOf('.');
      var name = dot > 0 ? fileName.substring(0, dot) : fileName;
      if (name.length > 20) name = name.substring(0, 20);
      final a = Asset(id: uid(), name: name.isEmpty ? 'Image' : name, png: n.png, w: n.w.toDouble(), h: n.h.toDouble());
      p.assets.add(a);
      changed();
      return a;
    } catch (_) {
      toast("Couldn't open that image");
      return null;
    }
  }

  void deleteAsset(Asset a) {
    p.objects.removeWhere((o) => o.asset == a.id);
    p.assets.remove(a);
    clearHistory(); // older scene states may still use it
    changed();
  }

  void duplicate(SceneObject o) {
    checkpoint();
    final c = o.copy()
      ..id = uid()
      ..name = '${o.name.length > 34 ? o.name.substring(0, 34) : o.name} copy';
    if (!c.isDraw) c.kf = {for (final e in c.kf.entries) e.key: e.value.copyWith(x: e.value.x + 16, y: e.value.y + 16)};
    p.objects.insert(p.objects.indexOf(o) + 1, c);
    sel = {c.id};
    changed();
  }

  void deleteSelection() {
    if (sel.isEmpty) return toast('Select something to delete');
    checkpoint();
    p.objects.removeWhere((o) => sel.contains(o.id));
    sel = {};
    changed();
  }

  void toFront(SceneObject o, bool front) {
    checkpoint();
    p.objects.remove(o);
    front ? p.objects.add(o) : p.objects.insert(0, o);
    changed();
  }

  void select(Set<String> ids) {
    sel = ids;
    if (ids.length == 1) _activeLayer = obj(ids.first)?.layer ?? _activeLayer;
    notifyListeners();
  }

  void toggleGroup() {
    if (group != null) {
      group = null;
    } else if (sel.length > 1) {
      group = {...sel};
    } else {
      toast('Select two or more objects first. Drag on empty space to select several.');
    }
    notifyListeners();
  }

  // ---------- Keys and frames ----------
  void setKey(SceneObject o, int f, Object? value) {
    checkpoint();
    if (o.isDraw) {
      value == null ? o.frames.remove(f) : o.frames[f] = value as Uint8List;
    } else {
      if (value == null) {
        if (o.kf.length < 2) return toast('An object needs at least one key');
        o.kf.remove(f);
      } else {
        o.kf[f] = value as KeyFrame;
      }
    }
    changed();
  }

  void setTweenEase(SceneObject o, int a, String? e) {
    checkpoint();
    o.kf[a] = e == null ? o.kf[a]!.copyWith(clearEase: true) : o.kf[a]!.copyWith(e: e);
    changed();
  }

  bool moveObjectKeys(SceneObject o, List<int> keys, int delta) {
    if (o.isDraw) {
      final next = moveKeys(o.frames, keys, delta, p.frames);
      if (next == null) return false;
      checkpoint();
      o.frames = next;
    } else {
      final next = moveKeys(o.kf, keys, delta, p.frames);
      if (next == null) return false;
      checkpoint();
      o.kf = next;
    }
    changed();
    return true;
  }

  bool moveTag(Tag t, int to) {
    if (to < 0 || to >= p.frames || p.tags.any((x) => x.frame == to)) return false;
    checkpoint();
    t.frame = to;
    changed();
    return true;
  }

  void setFrames(int n) {
    checkpoint();
    for (final o in p.objects) {
      if (o.isDraw) {
        o.frames.removeWhere((f, _) => f >= n);
        continue;
      }
      final last = at(o, n - 1);
      o.kf.removeWhere((f, _) => f >= n);
      if (o.kf.isEmpty) o.kf[n - 1] = last.rounded();
    }
    final removed = {for (final t in p.tags) if (t.frame >= n) t.id};
    p.tags.removeWhere((t) => removed.contains(t.id));
    for (final t in p.tags) {
      if (removed.contains(t.end)) t.end = 'next';
    }
    p.frames = n;
    changed();
  }

  void insertFrame(int f) {
    if (p.frames >= maxFrames) return toast('The timeline is as long as it can be');
    checkpoint();
    for (final o in p.objects) {
      o.isDraw ? o.frames = shiftFrames(o.frames, f, 1) : o.kf = shiftFrames(o.kf, f, 1);
    }
    for (final t in p.tags) {
      if (t.frame >= f) t.frame++;
    }
    p.frames++;
    changed();
  }

  void deleteFrame(int f) {
    if (p.frames <= 1) return toast('The timeline needs at least one frame');
    checkpoint();
    for (final o in p.objects) {
      if (o.isDraw) {
        o.frames = shiftFrames(o.frames, f, -1);
        continue;
      }
      final keep = at(o, f);
      o.kf = shiftFrames(o.kf, f, -1);
      if (o.kf.isEmpty) o.kf[math.min(f, p.frames - 2)] = keep.rounded();
    }
    final gone = {for (final t in p.tags) if (t.frame == f) t.id};
    p.tags.removeWhere((t) => gone.contains(t.id));
    for (final t in p.tags) {
      if (t.frame > f) t.frame--;
      if (gone.contains(t.end)) t.end = 'next';
    }
    p.frames--;
    changed();
  }

  // ---------- Tags ----------
  void addTagAt(int f) {
    final existing = p.tags.where((t) => t.frame == f).firstOrNull;
    if (existing != null) {
      selTag = existing.id;
      return notifyListeners();
    }
    checkpoint();
    var n = p.tags.length + 1;
    while (p.tags.any((t) => t.name == 'Part $n')) {
      n++;
    }
    final t = Tag(id: uid(), frame: f, name: 'Part $n');
    p.tags.add(t);
    selTag = t.id;
    changed();
  }

  void deleteTag(String id) {
    checkpoint();
    p.tags.removeWhere((t) => t.id == id);
    for (final t in p.tags) {
      if (t.end == id) t.end = 'next';
    }
    if (selTag == id) selTag = null;
    changed();
  }

  void editTag(Tag t, {String? name, String? end}) {
    checkpoint();
    if (name != null) t.name = name;
    if (end != null) t.end = end;
    changed();
  }

  // ---------- Layers ----------
  void addLayer() {
    checkpoint();
    var n = p.layers.length;
    while (p.layers.any((l) => l.name == 'Layer $n')) {
      n++;
    }
    final l = Layer(id: uid(), name: 'Layer $n');
    p.layers.insert(p.layers.indexWhere((x) => x.id == activeLayer) + 1, l);
    _activeLayer = l.id;
    changed();
  }

  void editLayer(Layer l, {String? name, bool? vis, bool? lock}) {
    checkpoint();
    if (name != null) l.name = name;
    if (vis != null) l.vis = vis;
    if (lock != null) l.lock = lock;
    changed();
  }

  void moveLayerBy(int d) {
    final i = p.layers.indexWhere((l) => l.id == activeLayer), j = i + d;
    if (j < 0 || j >= p.layers.length) return;
    checkpoint();
    p.layers.insert(j, p.layers.removeAt(i));
    changed();
  }

  void reorderLayer(String from, String to) {
    checkpoint();
    moveItem(p.layers, (Layer l) => l.id, from, to);
    changed();
  }

  void deleteLayer(Layer l) {
    if (p.layers.length < 2) return toast('Keep at least one layer');
    checkpoint();
    p.objects.removeWhere((o) => o.layer == l.id);
    p.layers.remove(l);
    _activeLayer = null;
    changed();
  }

  void moveToLayer(Iterable<String> ids, String layerId) {
    checkpoint();
    for (final id in ids) {
      obj(id)?.layer = layerId;
    }
    _activeLayer = layerId;
    changed();
  }

  // ---------- Drawing frames ----------
  void enterDraw(SceneObject o) {
    pause();
    if (!editable(o)) return toast('Show and unlock this layer to draw on it');
    checkpoint(); // the whole drawing session is one step in the main history
    drawId = o.id;
    _drawHist.clear();
    _drawRedo.clear();
    sel = {o.id};
    _activeLayer = o.layer;
    notifyListeners();
  }

  void exitDraw() {
    if (drawId == null) return;
    drawId = null;
    changed();
  }

  void startDrawing() {
    final only = sel.length == 1 ? obj(sel.first) : null;
    if (only != null && only.isDraw) return enterDraw(only);
    final l = layer(activeLayer)!;
    if (!l.vis || l.lock) return toast('Show and unlock "${l.name}" to draw on it');
    var n = p.objects.where((o) => o.isDraw).length + 1;
    while (p.objects.any((o) => o.name == 'Drawing $n')) {
      n++;
    }
    final o = SceneObject.draw(id: uid(), name: 'Drawing $n', layer: l.id);
    checkpoint();
    p.objects.add(o);
    changed();
    enterDraw(o);
  }

  /// Stores the drawing for the current frame (null clears it).
  void commitDrawFrame(Uint8List? png, ui.Image? image) {
    final o = obj(drawId);
    if (o == null) return;
    _drawHist.add((cur, o.frames[cur]));
    _drawRedo.clear();
    if (png == null) {
      o.frames.remove(cur);
    } else {
      if (image != null) putImage(png, image);
      o.frames[cur] = png;
    }
    changed();
  }

  void _drawStep(List<(int, Uint8List?)> from, List<(int, Uint8List?)> to) {
    final o = obj(drawId);
    if (o == null || from.isEmpty) return;
    final (f, png) = from.removeLast();
    to.add((f, o.frames[f]));
    png == null ? o.frames.remove(f) : o.frames[f] = png;
    cur = f;
    changed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }
}
