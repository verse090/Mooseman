// Animated GIF export. Frames are rendered here; encoding runs on a background isolate so the app stays responsive.
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../ui/scene_paint.dart';
import 'app_state.dart';
import 'model.dart';
import 'raster.dart';

Uint8List _encodeGif(({List<Uint8List> frames, int w, int h, int fps}) job) {
  final enc = img.GifEncoder(repeat: 0, quantizerType: img.QuantizerType.octree, dither: img.DitherKernel.none);
  final delay = (100 / job.fps).round().clamp(2, 1000); // GIF delays are in 1/100 s
  for (final f in job.frames) {
    enc.addFrame(img.Image.fromBytes(width: job.w, height: job.h, bytes: f.buffer, numChannels: 4), duration: delay);
  }
  return enc.finish()!;
}

/// Renders every frame start to end and returns GIF bytes.
/// shortcut: plays the timeline straight through and ignores tag loops (a loop would never end).
Future<Uint8List> exportGif(AppState s, {double scale = 1}) async {
  // Decode every image first so no frame renders with a missing picture.
  for (final a in s.p.assets) {
    if (s.image(a.png) == null) s.putImage(a.png, await decodeImage(a.png));
  }
  for (final o in s.p.objects.where((o) => o.isDraw)) {
    for (final png in o.frames.values) {
      if (s.image(png) == null) s.putImage(png, await decodeImage(png));
    }
  }
  final w = (stageW * scale).round(), h = (stageH * scale).round();
  final frames = <Uint8List>[];
  for (var f = 0; f < s.p.frames; f++) {
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec)..scale(scale);
    paintScene(c, s, f);
    frames.add(await rgbaOf(rec.endRecording().toImageSync(w, h)));
  }
  return compute(_encodeGif, (frames: frames, w: w, h: h, fps: s.p.fps));
}
