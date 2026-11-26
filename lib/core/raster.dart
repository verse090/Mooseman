// Image helpers: decode, encode, read pixels, rebuild from pixels.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

Future<ui.Image> decodeImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  return (await codec.getNextFrame()).image;
}

Future<Uint8List> encodePng(ui.Image image) async =>
    (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();

Future<Uint8List> rgbaOf(ui.Image image) async =>
    (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();

Future<ui.Image> imageFromRgba(Uint8List rgba, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

ui.Image blankImage(int w, int h) => paintOver(null, w, h, (_) {});

/// Draws with [paint] on top of [base] (or a blank image) and returns the result as a new image.
ui.Image paintOver(ui.Image? base, int w, int h, void Function(ui.Canvas c) paint) {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  if (base != null) c.drawImage(base, ui.Offset.zero, ui.Paint());
  paint(c);
  return rec.endRecording().toImageSync(w, h);
}

/// Re-encodes an image file as PNG, scaled down so the longest side is at most [max].
Future<({Uint8List png, int w, int h})> normalizeImport(Uint8List bytes, {int max = 2048}) async {
  final src = await decodeImage(bytes);
  final k = [1.0, max / src.width, max / src.height].reduce((a, b) => a < b ? a : b);
  final w = (src.width * k).round().clamp(1, max), h = (src.height * k).round().clamp(1, max);
  final out = paintOver(null, w, h, (c) => c.drawImageRect(src, ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()), ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..filterQuality = ui.FilterQuality.high));
  return (png: await encodePng(out), w: w, h: h);
}
