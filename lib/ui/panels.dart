// Panels shared by the desktop and phone layouts.

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/logic.dart';
import '../core/model.dart';
import '../core/storage.dart';
import 'common.dart';
import 'maker.dart';

// ---------- Asset library ----------

class AssetLibrary extends StatefulWidget {
  final bool grid; // big cards (phone page) or a compact dock (desktop)
  final VoidCallback? onUsed;
  const AssetLibrary({super.key, this.grid = false, this.onUsed});
  @override
  State<AssetLibrary> createState() => _AssetLibraryState();
}

class _AssetLibraryState extends State<AssetLibrary> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = context.app;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final list = s.p.assets.where((a) => a.name.toLowerCase().contains(_q.toLowerCase())).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search assets', isDense: true, border: OutlineInputBorder()),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(s.p.assets.isEmpty ? 'No assets yet. Import an image, or draw one in the Asset maker and press Save asset.' : 'No assets match.', style: Theme.of(context).textTheme.bodySmall),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: widget.grid ? 180 : 96, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: widget.grid ? 0.85 : 0.8),
                    itemCount: list.length,
                    itemBuilder: (context, i) => _AssetCard(list[i], onUsed: widget.onUsed),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              OutlinedButton.icon(onPressed: () => importInto(context, background: false), icon: const Icon(Icons.add_photo_alternate_outlined, size: 18), label: const Text('Image')),
              if (s.view == 'anim')
                OutlinedButton.icon(onPressed: () => importInto(context, background: true), icon: const Icon(Icons.wallpaper, size: 18), label: const Text('Background')),
            ]),
          ),
        ]);
      },
    );
  }
}

/// Imports an image: into the scene (or background) on the Animate tab, into the library on the Asset maker.
Future<void> importInto(BuildContext context, {required bool background}) async {
  final s = context.app;
  final f = await pickOne(FileType.image);
  if (f == null) return;
  final a = await s.importImage(f.bytes, f.name);
  if (a == null) return;
  if (s.view == 'anim') {
    s.addToScene(a, background: background);
  } else {
    s.toast('Image added to your assets');
  }
}

class _AssetCard extends StatelessWidget {
  final Asset a;
  final VoidCallback? onUsed;
  const _AssetCard(this.a, {this.onUsed});

  void _use(BuildContext context, {bool background = false}) {
    final s = context.app;
    if (s.view == 'anim') {
      s.addToScene(a, background: background);
    } else {
      context.maker.openAsLayer(a);
    }
    onUsed?.call();
  }

  void _menu(BuildContext context, Offset at) {
    final s = context.app;
    final n = s.p.objects.where((o) => o.asset == a.id).length;
    showMenuAt(context, at, [
      MenuItem('Add to the scene', icon: Icons.add, action: () {
        s.view = 'anim';
        s.addToScene(a);
        onUsed?.call();
      }),
      MenuItem('Add as background', icon: Icons.wallpaper, action: () {
        s.view = 'anim';
        s.addToScene(a, background: true);
        onUsed?.call();
      }),
      MenuItem('Edit in the Asset maker', icon: Icons.brush, action: () async {
        final m = context.maker;
        if (!await m.isEmpty() && m.editing != a.id && context.mounted &&
            !await confirm(context, 'Edit "${a.name}"? The current drawing will be cleared. Save it first if you want to keep it.', ok: 'Edit', danger: true)) {
          return;
        }
        await m.edit(a);
        s.view = 'assets';
        s.refresh();
        onUsed?.call();
      }),
      MenuItem('Rename', icon: Icons.edit_outlined, action: () async {
        final name = await askName(context, 'Asset name', a.name, max: 40);
        if (name != null) {
          a.name = name;
          s.changed();
        }
      }),
      const MenuItem.divider(),
      MenuItem('Delete', icon: Icons.delete_outline, action: () async {
        final used = n == 0 ? '' : " It's in the scene $n time${n > 1 ? 's' : ''}, and ${n > 1 ? 'those' : 'that'} will be removed too.";
        if (await confirm(context, 'Delete "${a.name}"?$used This can\'t be undone.', ok: 'Delete', danger: true)) s.deleteAsset(a);
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: '${a.name} · ${a.w.round()} × ${a.h.round()}',
      waitDuration: const Duration(milliseconds: 600),
      child: Material(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _use(context),
          onSecondaryTapDown: (d) => _menu(context, d.globalPosition),
          onLongPress: () {
            final box = context.findRenderObject() as RenderBox;
            _menu(context, box.localToGlobal(box.size.center(Offset.zero)));
          },
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: cs.outlineVariant)),
                  padding: const EdgeInsets.all(4),
                  child: Image.memory(a.png, fit: BoxFit.contain, gaplessPlayback: true),
                ),
              ),
              const SizedBox(height: 4),
              Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------- Inspector ----------

class Inspector extends StatelessWidget {
  const Inspector({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.app;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final only = s.sel.length == 1 ? s.obj(s.sel.first) : null;
        final t = s.tag(s.selTag);
        return ListView(padding: const EdgeInsets.all(12), children: [
          if (t != null) _TagCard(t),
          Text(s.sel.isEmpty ? 'Nothing selected' : s.sel.map((id) => s.obj(id)?.name ?? '').join(', '), style: Theme.of(context).textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (s.group != null && s.group!.every(s.sel.contains)) Text('Grouped', style: Theme.of(context).textTheme.bodySmall),
          if (only != null && !only.isDraw) _Transform(only),
          if (only != null && only.isDraw)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonalIcon(onPressed: () => s.enterDraw(only), icon: const Icon(Icons.edit), label: const Text('Draw frames')),
            ),
          if (s.sel.isNotEmpty) ...[
            const SectionLabel('Layer'),
            DropdownButton<String>(
              isExpanded: true,
              value: {for (final id in s.sel) s.obj(id)?.layer}.length == 1 ? s.obj(s.sel.first)?.layer : null,
              items: [for (final l in s.p.layers.reversed) DropdownMenuItem(value: l.id, child: Text(l.name))],
              onChanged: (v) => v == null ? null : s.moveToLayer(s.sel, v),
            ),
          ],
          const Divider(height: 28),
          Text('Animation', style: Theme.of(context).textTheme.titleSmall),
          const SectionLabel('Default easing'),
          DropdownButton<String>(
            isExpanded: true,
            value: s.p.ease,
            items: [for (final (id, label) in easeNames) DropdownMenuItem(value: id, child: Text(label))],
            onChanged: (v) {
              s.p.ease = v!;
              s.changed();
            },
          ),
          Row(children: [
            Expanded(child: NumField('Speed (fps)', s.p.fps.toDouble(), (v) {
              final n = v.round();
              if (n < 1 || n > maxFps) return s.toast('Speed can be 1 to $maxFps frames per second');
              s.p.fps = n;
              if (s.playing) s.resume();
              s.changed();
            }, decimals: 0)),
            const SizedBox(width: 8),
            Expanded(child: NumField('Length (frames)', s.p.frames.toDouble(), (v) {
              final n = v.round();
              if (n < 1 || n > maxFrames) return s.toast('Length can be 1 to $maxFrames frames');
              s.setFrames(n);
            }, decimals: 0)),
          ]),
          const SectionLabel('Onion skin'),
          SegmentedButton<int>(
            segments: const [ButtonSegment(value: 0, label: Text('Off')), ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2')), ButtonSegment(value: 3, label: Text('3'))],
            selected: {s.onion},
            showSelectedIcon: false,
            onSelectionChanged: (v) {
              s.onion = v.first;
              s.refresh();
            },
          ),
        ]);
      },
    );
  }
}

class _Transform extends StatelessWidget {
  final SceneObject o;
  const _Transform(this.o);
  @override
  Widget build(BuildContext context) {
    final s = context.app;
    final k = s.at(o, s.cur);
    void set(KeyFrame next) => s.setKey(o, s.cur, next.copyWith(e: o.kf[s.cur]?.e).rounded());
    final a = tweenStart(o.kf, s.cur);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Transform'),
      Row(children: [
        Expanded(child: NumField('X', k.x, (v) => set(k.copyWith(x: v)))),
        const SizedBox(width: 8),
        Expanded(child: NumField('Y', k.y, (v) => set(k.copyWith(y: v)))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: NumField('Width %', k.sx * 100, (v) => set(k.copyWith(sx: clampScale(v / 100))))),
        const SizedBox(width: 8),
        Expanded(child: NumField('Height %', k.sy * 100, (v) => set(k.copyWith(sy: clampScale(v / 100))))),
      ]),
      const SizedBox(height: 8),
      NumField('Rotate °', k.r, (v) => set(k.copyWith(r: v))),
      if (a != null) ...[
        const SectionLabel('Easing for this tween'),
        DropdownButton<String?>(
          isExpanded: true,
          value: o.kf[a]!.e,
          items: [
            const DropdownMenuItem(value: null, child: Text('Use the default')),
            for (final (id, label) in easeNames) DropdownMenuItem(value: id, child: Text(label)),
          ],
          onChanged: (v) => s.setTweenEase(o, a, v),
        ),
        SizedBox(height: 46, child: CustomPaint(painter: _CurvePainter(easeName(o.kf[a]!.e ?? s.p.ease), Theme.of(context).colorScheme))),
      ],
    ]);
  }
}

class _CurvePainter extends CustomPainter {
  final String ease;
  final ColorScheme cs;
  _CurvePainter(this.ease, this.cs);
  @override
  void paint(Canvas c, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6));
    c.drawRRect(r, Paint()..color = cs.surfaceContainerLow);
    final f = easings[ease]!, path = Path();
    for (var i = 0; i <= 60; i++) {
      final t = i / 60, x = 6 + t * (size.width - 12), y = size.height - 6 - f(t) * (size.height - 12);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    c.drawPath(path, Paint()
      ..color = cs.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6);
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.ease != ease;
}

class _TagCard extends StatelessWidget {
  final Tag t;
  const _TagCard(this.t);
  @override
  Widget build(BuildContext context) {
    final s = context.app;
    final opts = [('next', 'Continue to the next part'), ('loop', 'Loop this part'), ('stop', 'Stop'), for (final x in s.p.tags.where((x) => x != t)) (x.id, 'Go to "${x.name}"')];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.flag_outlined, size: 18),
            const SizedBox(width: 6),
            Expanded(child: Text(t.name, style: Theme.of(context).textTheme.titleSmall)),
            Tool(Icons.edit_outlined, 'Rename tag', () async {
              final n = await askName(context, 'Tag name', t.name);
              if (n != null) s.editTag(t, name: n);
            }, size: 32),
            Tool(Icons.delete_outline, 'Delete tag', () => s.deleteTag(t.id), size: 32),
          ]),
          const SectionLabel('When this part ends'),
          DropdownButton<String>(
            isExpanded: true,
            value: t.end,
            items: [for (final (v, l) in opts) DropdownMenuItem(value: v, child: Text(l, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => s.editTag(t, end: v),
          ),
        ]),
      ),
    );
  }
}

/// A number box that applies on Enter or when focus leaves.
class NumField extends StatefulWidget {
  final String label;
  final double value;
  final ValueChanged<double> onSubmit;
  final int decimals;
  const NumField(this.label, this.value, this.onSubmit, {super.key, this.decimals = 1});
  @override
  State<NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<NumField> {
  late final _c = TextEditingController(text: _fmt(widget.value));
  final _focus = FocusNode();

  String _fmt(double v) => v.toStringAsFixed(widget.decimals).replaceFirst(RegExp(r'\.0+$'), '');

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _apply();
    });
  }

  @override
  void didUpdateWidget(NumField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus) _c.text = _fmt(widget.value);
  }

  void _apply() {
    final v = double.tryParse(_c.text.trim());
    if (v == null || !v.isFinite) {
      _c.text = _fmt(widget.value);
      return;
    }
    if (_fmt(v) != _fmt(widget.value)) widget.onSubmit(v);
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        focusNode: _focus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        decoration: InputDecoration(labelText: widget.label, isDense: true, border: const OutlineInputBorder()),
        onSubmitted: (_) => _apply(),
      );
}

// ---------- Scene layers ----------

class SceneLayers extends StatelessWidget {
  const SceneLayers({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.app;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final top = s.p.layers.reversed.toList();
        return ListView(padding: const EdgeInsets.all(10), children: [
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) {
              if (from != to) s.reorderLayer(top[from].id, top[to].id);
            },
            children: [
              for (final (i, l) in top.indexed)
                Material(
                  key: ValueKey(l.id),
                  color: l.id == s.activeLayer ? cs.primaryContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => s.activeLayer = l.id,
                    child: Row(children: [
                      ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.drag_indicator, size: 18))),
                      Tool(l.vis ? Icons.visibility_outlined : Icons.visibility_off_outlined, l.vis ? 'Hide layer' : 'Show layer', () => s.editLayer(l, vis: !l.vis), size: 32),
                      Tool(l.lock ? Icons.lock_outline : Icons.lock_open_outlined, l.lock ? 'Unlock layer' : 'Lock layer', () => s.editLayer(l, lock: !l.lock), size: 32),
                      const SizedBox(width: 4),
                      Expanded(child: Text('${l.name}  ${s.p.objects.where((o) => o.layer == l.id).length}', overflow: TextOverflow.ellipsis)),
                      Tool(Icons.edit_outlined, 'Rename layer', () async {
                        final n = await askName(context, 'Layer name', l.name);
                        if (n != null) s.editLayer(l, name: n);
                      }, size: 32),
                    ]),
                  ),
                ),
            ],
          ),
          Wrap(spacing: 4, children: [
            Tool(Icons.add, 'Add layer', s.addLayer, size: 34),
            Tool(Icons.arrow_upward, 'Move layer up', () => s.moveLayerBy(1), size: 34),
            Tool(Icons.arrow_downward, 'Move layer down', () => s.moveLayerBy(-1), size: 34),
            Tool(Icons.delete_outline, 'Delete layer', () async {
              final l = s.layer(s.activeLayer)!;
              final n = s.p.objects.where((o) => o.layer == l.id).length;
              if (n == 0 || await confirm(context, 'Delete the layer "${l.name}" and the $n object${n > 1 ? 's' : ''} on it? You can undo this.', ok: 'Delete', danger: true)) s.deleteLayer(l);
            }, size: 34),
          ]),
        ]);
      },
    );
  }
}

// ---------- Playback and drawing bars ----------

class TransportBar extends StatelessWidget {
  final bool big;
  const TransportBar({super.key, this.big = false});
  @override
  Widget build(BuildContext context) {
    final s = context.app;
    final sz = big ? 46.0 : 34.0;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Row(mainAxisAlignment: big ? MainAxisAlignment.spaceEvenly : MainAxisAlignment.start, children: [
        if (!big) Tool(Icons.skip_previous, 'First frame', () => s.goTo(0), size: sz),
        Tool(Icons.navigate_before, 'Previous frame (,)', () => s.goTo(s.cur - 1), size: sz),
        Tool(s.playing ? Icons.pause : Icons.play_arrow, s.playing ? 'Pause (Space)' : 'Play from the start (Space)', s.playOrPause, on: true, size: big ? 56 : sz),
        if (s.paused && !s.playing) Tool(Icons.play_circle_outline, 'Resume', s.resume, size: sz),
        Tool(Icons.navigate_next, 'Next frame (.)', () => s.goTo(s.cur + 1), size: sz),
        if (!big) Tool(Icons.skip_next, 'Last frame', () => s.goTo(s.p.frames - 1), size: sz),
        const SizedBox(width: 8),
        SizedBox(width: big ? 84 : 76, child: NumField('Frame', s.cur + 1.0, (v) {
          final f = v.round();
          if (f < 1 || f > s.p.frames) return s.toast('Pick a frame from 1 to ${s.p.frames}');
          s.goTo(f - 1);
        }, decimals: 0)),
        Padding(padding: const EdgeInsets.only(left: 6), child: Text('/ ${s.p.frames}')),
        if (!big) ...[
          const SizedBox(width: 12),
          Tool(Icons.layers_outlined, 'Onion skin: ${s.onion == 0 ? 'off' : '${s.onion} behind'}', () {
            s.onion = (s.onion + 1) % 4;
            s.refresh();
          }, on: s.onion > 0, size: sz),
        ],
      ]),
    );
  }
}

class DrawBar extends StatelessWidget {
  const DrawBar({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.app;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final o = s.obj(s.drawId);
        if (o == null) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.all(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
              Text(o.name, style: Theme.of(context).textTheme.titleSmall),
              Tool(Icons.brush, 'Brush', () {
                s.drawTool = 'brush';
                s.refresh();
              }, on: s.drawTool == 'brush'),
              Tool(Icons.auto_fix_normal, 'Eraser', () {
                s.drawTool = 'erase';
                s.refresh();
              }, on: s.drawTool == 'erase'),
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () async {
                  final c = await pickColor(context, s.drawColor);
                  if (c != null) {
                    s.drawColor = c;
                    s.refresh();
                  }
                },
                child: Container(width: 28, height: 28, decoration: BoxDecoration(color: Color(s.drawColor), shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.outline))),
              ),
              SizedBox(
                width: 140,
                child: Slider(value: s.drawSize, min: 1, max: 40, onChanged: (v) {
                  s.drawSize = v;
                  s.refresh();
                }),
              ),
              Tool(Icons.layers_clear_outlined, 'Clear this frame', o.frames.containsKey(s.cur) ? () => s.commitDrawFrame(null, null) : null),
              FilledButton(onPressed: s.exitDraw, child: const Text('Done')),
            ]),
          ),
        );
      },
    );
  }
}

