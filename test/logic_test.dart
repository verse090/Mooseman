import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mooseman/core/logic.dart';
import 'package:mooseman/core/model.dart';

void main() {
  test('posAt tweens position, stretch and rotation, and holds at the ends', () {
    final kf = {10: const KeyFrame(x: 100, y: 50, sx: 3, sy: 0.5, r: 90), 0: const KeyFrame(x: 0, y: 0)};
    expect(posAt(kf, 5, 'linear'), const KeyFrame(x: 50, y: 25, sx: 2, sy: 0.75, r: 45));
    expect(posAt(kf, 5, 'l').x, 50);
    expect(posAt(kf, 2.5, 'e').x, 12.5);
    expect(posAt(kf, -3, 'inout'), const KeyFrame(x: 0, y: 0));
    expect(posAt(kf, 20, 'inout'), const KeyFrame(x: 100, y: 50, sx: 3, sy: 0.5, r: 90));
  });

  test('each tween can have its own easing, and every easing runs 0 to 1', () {
    final kf = {0: const KeyFrame(x: 0, y: 0, e: 'hold'), 10: const KeyFrame(x: 100, y: 0, e: 'linear'), 20: const KeyFrame(x: 200, y: 0)};
    expect(posAt(kf, 5, 'inout').x, 0);
    expect(posAt(kf, 15, 'inout').x, 150);
    easings.forEach((name, fn) {
      expect(fn(0).abs() < 1e-9, isTrue, reason: name);
      expect((fn(1) - 1).abs() < 1e-9, isTrue, reason: name);
    });
  });

  test('tweenStart, drawnAt, shiftFrames, moveKeys', () {
    final kf = {2: 0, 8: 0, 12: 0};
    expect(tweenStart(kf, 7), 2);
    expect(tweenStart(kf, 8), 8);
    expect(tweenStart(kf, 12), null);
    expect(drawnAt({0: 'a', 4: 'b'}, 3), 'a');
    expect(drawnAt({5: 'x'}, 2), null);
    expect(shiftFrames({0: 'a', 3: 'b', 5: 'c'}, 3, 1), {0: 'a', 4: 'b', 6: 'c'});
    expect(shiftFrames({0: 'a', 3: 'b', 5: 'c'}, 3, -1), {0: 'a', 4: 'c'});
    expect(moveKeys({0: 'a', 4: 'b', 8: 'c'}, [0, 4], 1, 10), {1: 'a', 5: 'b', 8: 'c'});
    expect(moveKeys({0: 'a', 4: 'b'}, [4], -4, 10), null);
    expect(moveKeys({0: 'a', 4: 'b'}, [4], 6, 10), null);
  });

  test('nextFrame follows tag rules', () {
    expect(nextFrame(9, 10, []), 0);
    final tags = [Tag(id: 'walk', frame: 0, name: 'Walk', end: 'loop'), Tag(id: 'jump', frame: 5, name: 'Jump', end: 'walk'), Tag(id: 'end', frame: 8, name: 'End', end: 'stop')];
    expect(nextFrame(2, 10, tags), 3);
    expect(nextFrame(4, 10, tags), 0);
    expect(nextFrame(7, 10, tags), 0);
    expect(nextFrame(9, 10, tags), -1);
    expect(nextFrame(1, 10, [Tag(id: 'b', frame: 5, name: 'B', end: 'loop')]), 2);
  });

  test('floodFill stops at walls, alphaBounds finds pixels', () {
    const w = 4, h = 2;
    final d = Uint8List(w * h * 4);
    for (final y in [0, 1]) {
      d[(y * w + 2) * 4 + 3] = 255;
    }
    expect(floodFill(d, w, h, 0, 0, 255, 0, 0), isTrue);
    expect(d.sublist(0, 4), [255, 0, 0, 255]);
    expect(d[3 * 4 + 3], 0);
    expect(floodFill(d, w, h, 0, 0, 255, 0, 0), isFalse);
    final e = Uint8List(5 * 5 * 4);
    expect(alphaBounds(e, 5, 5), null);
    e[(2 * 5 + 1) * 4 + 3] = 255;
    e[(3 * 5 + 3) * 4 + 3] = 10;
    expect(alphaBounds(e, 5, 5), (x: 1, y: 2, w: 3, h: 2));
  });

  test('project files are validated and round-trip', () {
    const url = 'data:image/png;base64,AAAA';
    final p = Project.fromJson({
      'frames': 12, 'fps': 8, 'ease': 'l',
      'assets': [{'id': 'a', 'name': 'Cat', 'url': url, 'w': 10, 'h': 10}],
      'objects': [
        {'id': 'o', 'asset': 'a', 'w': 10, 'h': 10, 'kf': {'0': {'x': 1, 'y': 2}, '3': {'x': 1, 'y': 2, 's': 999, 'r': 30, 'e': 'bounce'}, '50': {'x': 0, 'y': 0}}},
        {'id': 'd', 'type': 'draw', 'frames': {'0': url, '2': 'javascript:x'}},
      ],
      'tags': [{'id': 't1', 'frame': 0, 'name': 'Intro', 'end': 'nope'}],
    });
    expect(p.ease, 'linear');
    expect(p.objects[0].kf, {0: const KeyFrame(x: 1, y: 2), 3: const KeyFrame(x: 1, y: 2, sx: 20, sy: 20, r: 30, e: 'bounce')});
    expect(p.objects[1].frames.keys, [0]);
    expect(p.tags.single.end, 'next');
    expect(p.layers.single.id, 'l1');
    final again = Project.decode(p.encode());
    expect(again.objects[0].kf, p.objects[0].kf);
    expect(Project.fromJson({'assets': [], 'objects': [], 'frames': 50000}).frames, 50000);
    expect(() => Project.fromJson({'assets': [{'id': 'a', 'url': 'javascript:alert(1)', 'w': 1, 'h': 1}], 'objects': []}), throwsFormatException);
    expect(() => Project.fromJson({'assets': [], 'objects': [{'id': 'o', 'asset': 'x', 'w': 1, 'h': 1, 'kf': {'0': {'x': 0, 'y': 0}}}]}), throwsFormatException);
    expect(() => Project.fromJson(null), throwsFormatException);
  });
}
