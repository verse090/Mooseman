// Pure animation logic with no Flutter imports, so it is easy to test.
import 'dart:math' as math;
import 'dart:typed_data';

typedef Ease = double Function(double t);

double _bounceOut(double t) {
  const n = 7.5625, d = 2.75;
  if (t < 1 / d) return n * t * t;
  if (t < 2 / d) return n * (t -= 1.5 / d) * t + 0.75;
  if (t < 2.5 / d) return n * (t -= 2.25 / d) * t + 0.9375;
  return n * (t -= 2.625 / d) * t + 0.984375;
}

double _easeInOut(double t) => t < 0.5 ? 2 * t * t : 1 - math.pow(-2 * t + 2, 2) / 2;

final Map<String, Ease> easings = {
  'linear': (t) => t,
  'inout': _easeInOut,
  'in': (t) => t * t * t,
  'out': (t) => 1 - math.pow(1 - t, 3).toDouble(),
  'back': (t) => 1 + 2.70158 * math.pow(t - 1, 3) + 1.70158 * math.pow(t - 1, 2),
  'bounce': _bounceOut,
  'elastic': (t) => t == 0 || t == 1 ? t : math.pow(2, -10 * t) * math.sin((t * 10 - 0.75) * (2 * math.pi) / 3) + 1,
  'hold': (t) => t < 1 ? 0 : 1,
};

const easeNames = <(String, String)>[
  ('linear', 'Linear'), ('inout', 'Ease in and out'), ('in', 'Ease in'), ('out', 'Ease out'),
  ('back', 'Overshoot'), ('bounce', 'Bounce'), ('elastic', 'Elastic'), ('hold', 'Hold, then jump'),
];

/// Accepts easing ids from older web projects ('e', 'l') too.
String easeName(String? e) {
  if (e != null && easings.containsKey(e)) return e;
  if (e == 'l') return 'linear';
  return 'inout';
}

/// One keyframe: position, stretch, rotation (degrees) and the easing of the tween that starts here.
class KeyFrame {
  final double x, y, sx, sy, r;
  final String? e;
  const KeyFrame({required this.x, required this.y, this.sx = 1, this.sy = 1, this.r = 0, this.e});

  KeyFrame copyWith({double? x, double? y, double? sx, double? sy, double? r, String? e, bool clearEase = false}) =>
      KeyFrame(x: x ?? this.x, y: y ?? this.y, sx: sx ?? this.sx, sy: sy ?? this.sy, r: r ?? this.r, e: clearEase ? null : (e ?? this.e));

  /// Rounded so saved files stay small and stable.
  KeyFrame rounded() => KeyFrame(x: x.roundToDouble(), y: y.roundToDouble(), sx: _r3(sx), sy: _r3(sy), r: _r3(r), e: e);
  static double _r3(double v) => (v * 1000).round() / 1000;

  @override
  bool operator ==(Object other) => other is KeyFrame && other.x == x && other.y == y && other.sx == sx && other.sy == sy && other.r == r && other.e == e;
  @override
  int get hashCode => Object.hash(x, y, sx, sy, r, e);
  @override
  String toString() => 'KeyFrame($x, $y, $sx, $sy, $r, $e)';
}

List<int> sortedKeys(Map<int, Object?> map) => map.keys.toList()..sort();

/// Transform at frame [f], tweened between keys. Each key's own easing wins over [ease].
KeyFrame posAt(Map<int, KeyFrame> kf, num f, String ease) {
  final k = sortedKeys(kf);
  if (f <= k.first) return kf[k.first]!.copyWith(clearEase: true);
  if (f >= k.last) return kf[k.last]!.copyWith(clearEase: true);
  var i = 0;
  while (k[i + 1] < f) {
    i++;
  }
  final a = k[i], b = k[i + 1], A = kf[a]!, B = kf[b]!;
  final t = easings[easeName(A.e ?? ease)]!((f - a) / (b - a));
  double mix(double u, double v) => u + (v - u) * t;
  return KeyFrame(x: mix(A.x, B.x), y: mix(A.y, B.y), sx: mix(A.sx, B.sx), sy: mix(A.sy, B.sy), r: mix(A.r, B.r));
}

/// The key a tween at frame [f] starts from, or null if [f] is not in a tween.
int? tweenStart(Map<int, Object?> kf, int f) {
  final k = sortedKeys(kf);
  for (var i = k.length - 2; i >= 0; i--) {
    if (k[i] <= f && f < k[i + 1]) return k[i];
  }
  return null;
}

/// Drawn frames hold until the next drawing.
T? drawnAt<T>(Map<int, T> frames, int f) {
  T? best;
  for (final k in sortedKeys(frames)) {
    if (k > f) break;
    best = frames[k];
  }
  return best;
}

/// Insert (delta 1) or delete (delta -1) a frame at [at]. Returns a new map.
Map<int, T> shiftFrames<T>(Map<int, T> map, int at, int delta) {
  final out = <int, T>{};
  for (final k in sortedKeys(map)) {
    if (delta < 0 && k == at) continue;
    out[k >= at ? k + delta : k] = map[k] as T;
  }
  return out;
}

/// Moves keys [from] by [delta]. Returns null if a key would leave the timeline or hit a key that isn't moving.
Map<int, T>? moveKeys<T>(Map<int, T> map, List<int> from, int delta, int frames) {
  final moving = from.toSet();
  final out = <int, T>{for (final k in map.keys) if (!moving.contains(k)) k: map[k] as T};
  for (final k in from) {
    final n = k + delta;
    if (n < 0 || n >= frames || out.containsKey(n)) return null;
    out[n] = map[k] as T;
  }
  return out;
}

/// A named part of the timeline. [end] is 'next', 'loop', 'stop' or another tag's id.
class Tag {
  String id, name, end;
  int frame;
  Tag({required this.id, required this.frame, required this.name, this.end = 'next'});
  Tag copy() => Tag(id: id, frame: frame, name: name, end: end);
}

/// Frame playback moves to after [cur], following tag rules. -1 means stop.
int nextFrame(int cur, int frames, List<Tag> tags) {
  final sorted = [...tags]..sort((a, b) => a.frame.compareTo(b.frame));
  Tag? tag;
  for (final t in sorted) {
    if (t.frame <= cur) tag = t;
  }
  final after = sorted.where((t) => t.frame > cur).firstOrNull;
  final end = after != null ? after.frame - 1 : frames - 1;
  if (cur < end) return cur + 1;
  final onward = after?.frame ?? 0;
  if (tag == null || tag.end == 'next') return onward;
  if (tag.end == 'loop') return tag.frame;
  if (tag.end == 'stop') return -1;
  return tags.where((t) => t.id == tag!.end).firstOrNull?.frame ?? onward;
}

/// Moves the item with [fromId] to where [toId] is.
void moveItem<T>(List<T> list, String Function(T) id, String fromId, String toId) {
  final i = list.indexWhere((x) => id(x) == fromId), j = list.indexWhere((x) => id(x) == toId);
  if (i < 0 || j < 0 || i == j) return;
  list.insert(j, list.removeAt(i));
}

/// Flood fill on straight RGBA bytes. Returns true if anything changed.
bool floodFill(Uint8List d, int w, int h, int x0, int y0, int r, int g, int b, {int tolerance = 60}) {
  if (x0 < 0 || y0 < 0 || x0 >= w || y0 >= h) return false;
  final i0 = (y0 * w + x0) * 4;
  final t = [d[i0], d[i0 + 1], d[i0 + 2], d[i0 + 3]];
  if (t[3] == 255 && t[0] == r && t[1] == g && t[2] == b) return false;
  final seen = Uint8List(w * h);
  final stack = <int>[x0, y0];
  while (stack.isNotEmpty) {
    final y = stack.removeLast(), x = stack.removeLast();
    if (x < 0 || y < 0 || x >= w || y >= h) continue;
    final k = y * w + x;
    if (seen[k] == 1) continue;
    seen[k] = 1;
    final i = k * 4;
    if ((d[i] - t[0]).abs() + (d[i + 1] - t[1]).abs() + (d[i + 2] - t[2]).abs() + (d[i + 3] - t[3]).abs() > tolerance) continue;
    d[i] = r;
    d[i + 1] = g;
    d[i + 2] = b;
    d[i + 3] = 255;
    stack.addAll([x + 1, y, x - 1, y, x, y + 1, x, y - 1]);
  }
  return true;
}

/// Box around non-transparent pixels, or null if empty.
({int x, int y, int w, int h})? alphaBounds(Uint8List d, int w, int h) {
  var x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (d[(y * w + x) * 4 + 3] != 0) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    }
  }
  return x1 < 0 ? null : (x: x0, y: y0, w: x1 - x0 + 1, h: y1 - y0 + 1);
}

double clampScale(double s) => s.clamp(0.05, 20).toDouble();
