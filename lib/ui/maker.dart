// Asset maker UI: the drawing canvas, tool list and side panel.
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/storage.dart';
import 'common.dart';
import 'maker_state.dart';

const swatches = [0xFF2C2C2A, 0xFFFFFFFF, 0xFFD85A30, 0xFFEF9F27, 0xFF639922, 0xFF1D9E75, 0xFF378ADD, 0xFF534AB7, 0xFFD4537E, 0xFF888780];

const makerTools = [
  ('brush', Icons.brush, 'Brush'), ('erase', Icons.auto_fix_normal, 'Eraser'), ('line', Icons.horizontal_rule, 'Line'),
  ('rect', Icons.crop_square, 'Rectangle'), ('ell', Icons.circle_outlined, 'Ellipse'), ('fill', Icons.format_color_fill, 'Fill bucket'),
  ('pick', Icons.colorize, 'Eyedropper'),
];

class MakerCanvas extends StatefulWidget {
  const MakerCanvas({super.key});
  @override
  State<MakerCanvas> createState() => _MakerCanvasState();
}

class _MakerCanvasState extends State<MakerCanvas> {
  List<Offset>? _pts;
  double _scale = 1;

  MakerState get m => context.maker;

  @override
  Widget build(BuildContext context) {
    final maker = context.maker;
    return ListenableBuilder(
      listenable: maker,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        _scale = math.min((box.maxWidth - 24) / maker.w, (box.maxHeight - 24) / maker.h);
        final px = maker.size / _scale; // brush size stays the same on screen at any canvas size
        Offset toCanvas(Offset local) => local / _scale;
        return Center(
          child: Container(
            decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
            child: SizedBox(
              width: maker.w * _scale,
              height: maker.h * _scale,
              child: Listener(
                onPointerDown: (e) {
                  final p = toCanvas(e.localPosition);
                  if (maker.tool == 'fill') {
                    maker.fillAt(p);
                    return;
                  }
                  if (maker.tool == 'pick') {
                    maker.pickColorAt(p);
                    return;
                  }
                  setState(() => _pts = [p, p + const Offset(0.01, 0)]);
                },
                onPointerMove: (e) {
                  if (_pts == null) return;
                  final p = toCanvas(e.localPosition);
                  setState(() => maker.tool == 'brush' || maker.tool == 'erase' ? _pts!.add(p) : _pts = [_pts!.first, p]);
                },
                onPointerUp: (_) {
                  if (_pts == null) return;
                  maker.commitStroke(_pts!, px);
                  setState(() => _pts = null);
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.precise,
                  child: CustomPaint(painter: _MakerPainter(maker, _scale, _pts, px)),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _MakerPainter extends CustomPainter {
  final MakerState m;
  final double scale, px;
  final List<Offset>? pts;
  _MakerPainter(this.m, this.scale, this.pts, this.px);

  @override
  void paint(Canvas c, Size size) {
    c.clipRect(Offset.zero & size);
    c.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    c.scale(scale);
    final full = Rect.fromLTWH(0, 0, m.w.toDouble(), m.h.toDouble());
    if (m.reference != null) {
      final r = m.reference!;
      final k = math.min(m.w / r.width, m.h / r.height);
      final dst = Rect.fromCenter(center: full.center, width: r.width * k, height: r.height * k);
      c.drawImageRect(r, Rect.fromLTWH(0, 0, r.width.toDouble(), r.height.toDouble()), dst, Paint()..color = Color.fromRGBO(0, 0, 0, m.refOpacity));
    }
    for (final l in m.layers) {
      if (!l.vis) continue;
      final live = pts != null && l == m.cur;
      c.saveLayer(full, Paint()..color = Color.fromRGBO(0, 0, 0, l.op));
      c.drawImage(l.img, Offset.zero, Paint());
      if (live) c.drawPath(m.pathFor(pts!), m.strokePaint(px));
      c.restore();
    }
    if (m.mirror) {
      final dash = Paint()
        ..color = const Color(0xFF378ADD)
        ..strokeWidth = 1 / scale;
      for (var y = 0.0; y < m.h; y += 10 / scale) {
        c.drawLine(Offset(m.w / 2, y), Offset(m.w / 2, y + 5 / scale), dash);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

/// Tool buttons: a column on desktop, a wrapping row on phones.
class MakerTools extends StatelessWidget {
  final Axis direction;
  const MakerTools({super.key, this.direction = Axis.vertical});
  @override
  Widget build(BuildContext context) {
    final m = context.maker;
    final size = isWide(context) ? 38.0 : 46.0;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) => Wrap(
        direction: direction,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (id, icon, tip) in makerTools) Tool(icon, tip, () => m.setTool(id), on: m.tool == id, size: size),
          Tool(Icons.flip, 'Flip layer', m.flipLayer, size: size),
          Tool(Icons.layers_clear_outlined, 'Clear layer', m.clearLayer, size: size),
        ],
      ),
    );
  }
}

Future<int?> pickColor(BuildContext context, int initial) {
  var hsv = HSVColor.fromColor(Color(initial));
  return showDialog<int>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Color'),
        content: SizedBox(
          width: 300,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(height: 48, decoration: BoxDecoration(color: hsv.toColor(), borderRadius: BorderRadius.circular(8), border: Border.all(color: Theme.of(c).colorScheme.outlineVariant))),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in swatches)
                InkWell(
                  onTap: () => set(() => hsv = HSVColor.fromColor(Color(s))),
                  child: Container(width: 28, height: 28, decoration: BoxDecoration(color: Color(s), shape: BoxShape.circle, border: Border.all(color: Theme.of(c).colorScheme.outline))),
                ),
            ]),
            _slider('Hue', hsv.hue, 360, (v) => set(() => hsv = hsv.withHue(v))),
            _slider('Saturation', hsv.saturation, 1, (v) => set(() => hsv = hsv.withSaturation(v))),
            _slider('Brightness', hsv.value, 1, (v) => set(() => hsv = hsv.withValue(v))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, hsv.toColor().toARGB32()), child: const Text('Use color')),
        ],
      ),
    ),
  );
}

Widget _slider(String label, double v, double max, ValueChanged<double> onChanged) => Row(children: [
      SizedBox(width: 82, child: Text(label)),
      Expanded(child: Slider(value: v.clamp(0, max), max: max, onChanged: onChanged)),
    ]);

/// Colors, brush, canvas size, reference, layers and save.
class MakerPanel extends StatelessWidget {
  const MakerPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final m = context.maker;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) => ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _newAsset(context), icon: const Icon(Icons.note_add_outlined), label: const Text('New asset'))),
        ]),
        if (m.editingAsset != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('Editing "${m.editingAsset!.name}". Save updates it everywhere it is used.', style: Theme.of(context).textTheme.bodySmall)),
        const SectionLabel('Color'),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final s in swatches)
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => m.set(color: s),
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(color: Color(s), shape: BoxShape.circle, border: Border.all(color: m.color == s ? cs.onSurface : cs.outlineVariant, width: m.color == s ? 2.5 : 1)),
              ),
            ),
          Tool(Icons.palette_outlined, 'Custom color', () async {
            final c = await pickColor(context, m.color);
            if (c != null) m.set(color: c);
          }, size: 32),
        ]),
        const SectionLabel('Brush size'),
        Slider(value: m.size, min: 1, max: 120, label: '${m.size.round()}', divisions: 119, onChanged: (v) => m.set(size: v)),
        SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Filled shapes'), value: m.filled, onChanged: (v) => m.set(filled: v)),
        SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Mirror drawing'), value: m.mirror, onChanged: (v) => m.set(mirror: v)),
        const SectionLabel('Canvas size (pixels)'),
        _CanvasSize(m),
        const SectionLabel('Reference image'),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.image_outlined),
              label: Text(m.reference == null ? 'Import' : 'Replace'),
              onPressed: () async {
                final f = await pickOne(FileType.image);
                if (f != null) await m.setReference(f.bytes).catchError((Object _) => m.app.toast("Couldn't open that image"));
              },
            ),
          ),
          if (m.reference != null) Tool(Icons.close, 'Remove reference', () => m.setReference(null)),
        ]),
        if (m.reference != null) Slider(value: m.refOpacity, min: 0.1, max: 0.8, onChanged: (v) => m.set(refOpacity: v)),
        const SectionLabel('Layers'),
        const MakerLayers(),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: () => m.save(), icon: const Icon(Icons.save_outlined), label: const Text('Save asset')),
        if (m.editingAsset != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: OutlinedButton.icon(onPressed: () => m.save(asNew: true), icon: const Icon(Icons.copy), label: const Text('Save as a new asset'))),
      ]),
    );
  }

  Future<void> _newAsset(BuildContext context) async {
    final m = context.maker;
    if (!await m.isEmpty() && context.mounted && !await confirm(context, 'Start a new asset? The current drawing will be cleared. Save it first if you want to keep it.', ok: 'Start new', danger: true)) return;
    m.reset();
  }
}

class _CanvasSize extends StatefulWidget {
  final MakerState m;
  const _CanvasSize(this.m);
  @override
  State<_CanvasSize> createState() => _CanvasSizeState();
}

class _CanvasSizeState extends State<_CanvasSize> {
  late final _w = TextEditingController(text: '${widget.m.w}'), _h = TextEditingController(text: '${widget.m.h}');

  @override
  void didUpdateWidget(_CanvasSize old) {
    super.didUpdateWidget(old);
    _w.text = '${widget.m.w}';
    _h.text = '${widget.m.h}';
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String l) => InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder());
    return Row(children: [
      Expanded(child: TextField(controller: _w, decoration: deco('Width'), keyboardType: TextInputType.number)),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('×')),
      Expanded(child: TextField(controller: _h, decoration: deco('Height'), keyboardType: TextInputType.number)),
      const SizedBox(width: 6),
      FilledButton.tonal(
        onPressed: () {
          final w = int.tryParse(_w.text), h = int.tryParse(_h.text);
          if (w == null || h == null || w < minCanvas || h < minCanvas || w > maxCanvas || h > maxCanvas) {
            return widget.m.app.toast('Canvas size can be $minCanvas to $maxCanvas pixels');
          }
          widget.m.setSize(w, h);
        },
        child: const Text('Apply'),
      ),
    ]);
  }
}

class MakerLayers extends StatelessWidget {
  const MakerLayers({super.key});
  @override
  Widget build(BuildContext context) {
    final m = context.maker;
    final cs = Theme.of(context).colorScheme;
    final top = m.layers.reversed.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorderItem: m.reorder,
        children: [
          for (final (i, l) in top.indexed)
            Material(
              key: ValueKey(l.id),
              color: l == m.cur ? cs.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => m.select(l),
                child: Row(children: [
                  ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.drag_indicator, size: 18))),
                  Tool(l.vis ? Icons.visibility_outlined : Icons.visibility_off_outlined, l.vis ? 'Hide layer' : 'Show layer', () => m.setLayer(l, vis: !l.vis), size: 32),
                  const SizedBox(width: 4),
                  Expanded(child: Text(l.name, overflow: TextOverflow.ellipsis)),
                  Tool(Icons.edit_outlined, 'Rename layer', () async {
                    final n = await askName(context, 'Layer name', l.name);
                    if (n != null) m.setLayer(l, name: n);
                  }, size: 32),
                ]),
              ),
            ),
        ],
      ),
      Wrap(spacing: 4, children: [
        Tool(Icons.add, 'Add layer', m.newLayer, size: 34),
        Tool(Icons.copy, 'Duplicate layer', m.duplicateLayer, size: 34),
        Tool(Icons.arrow_upward, 'Move layer up', () => m.moveLayer(1), size: 34),
        Tool(Icons.arrow_downward, 'Move layer down', () => m.moveLayer(-1), size: 34),
        Tool(Icons.delete_outline, 'Delete layer', m.deleteLayer, size: 34),
      ]),
      if (m.cur != null) ...[
        const SectionLabel('Layer opacity'),
        Slider(value: m.cur!.op, onChanged: (v) => m.setLayer(m.cur!, op: v)),
      ],
    ]);
  }
}
