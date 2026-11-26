// Timeline: frame numbers, tags, layers and objects. Only visible cells are painted, so length has no practical limit.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/model.dart';
import 'common.dart';

enum _Kind { header, tags, layer, object }

class _Row {
  final _Kind kind;
  final Layer? layer;
  final SceneObject? obj;
  const _Row(this.kind, {this.layer, this.obj});
}

class _KeyDrag {
  final String? obj, tag;
  final List<int> keys;
  final int from;
  int delta = 0;
  bool moved = false;
  _KeyDrag({this.obj, this.tag, required this.keys, required this.from});
}

class TimelineView extends StatefulWidget {
  const TimelineView({super.key});
  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  final _h = ScrollController();
  _KeyDrag? _drag;
  Offset? _downAt;
  int _lastCur = -1;

  AppState get s => context.app;

  @override
  void dispose() {
    _h.dispose();
    super.dispose();
  }

  List<_Row> _rows() => [
        const _Row(_Kind.header),
        const _Row(_Kind.tags),
        for (final l in s.p.layers.reversed) ...[
          _Row(_Kind.layer, layer: l),
          for (final o in s.p.objects.where((o) => o.layer == l.id).toList().reversed) _Row(_Kind.object, layer: l, obj: o),
        ],
      ];

  ({int f, _Row row})? _cellAt(Offset local, List<_Row> rows, double cw, double rh) {
    final r = local.dy ~/ rh;
    if (r < 0 || r >= rows.length) return null;
    return (f: (local.dx ~/ cw).clamp(0, s.p.frames - 1), row: rows[r]);
  }

  void _keepVisible(double cw, double view) {
    if (!_h.hasClients || _lastCur == s.cur) return;
    _lastCur = s.cur;
    final x = s.cur * cw;
    if (x < _h.offset || x > _h.offset + view - cw) _h.jumpTo(math.max(0.0, x - view / 3).clamp(0.0, _h.position.maxScrollExtent));
  }

  void _down(PointerDownEvent e, List<_Row> rows, double cw, double rh) {
    if (e.buttons == kSecondaryMouseButton) return;
    _downAt = e.localPosition;
    final c = _cellAt(e.localPosition, rows, cw, rh);
    if (c == null) return;
    if (c.row.kind == _Kind.tags) {
      final t = s.p.tags.where((t) => t.frame == c.f).firstOrNull;
      if (t != null) _drag = _KeyDrag(tag: t.id, keys: [c.f], from: c.f);
    } else if (c.row.kind == _Kind.object && s.editable(c.row.obj!)) {
      final o = c.row.obj!;
      if (o.keys.containsKey(c.f)) {
        _drag = _KeyDrag(obj: o.id, keys: [c.f], from: c.f);
      } else if (!o.isDraw) {
        // Grabbing the middle of a tween moves the whole tween.
        final a = tweenStart(o.kf, c.f);
        if (a != null) {
          final ks = sortedKeys(o.kf);
          _drag = _KeyDrag(obj: o.id, keys: [a, ks[ks.indexOf(a) + 1]], from: c.f);
        }
      }
    }
  }

  void _move(PointerMoveEvent e, double cw) {
    final d = _drag;
    if (d == null) return;
    final delta = (e.localPosition.dx ~/ cw) - d.from;
    if (delta == d.delta) return;
    setState(() {
      d.delta = delta;
      d.moved = d.moved || delta != 0;
    });
  }

  void _up(PointerUpEvent e, List<_Row> rows, double cw, double rh) {
    final d = _drag;
    _drag = null;
    if (d != null && d.moved) {
      if (d.delta != 0) {
        bool ok;
        if (d.tag != null) {
          ok = s.moveTag(s.tag(d.tag)!, d.from + d.delta);
        } else {
          ok = s.moveObjectKeys(s.obj(d.obj)!, d.keys, d.delta);
          if (ok) s.goTo(d.from + d.delta);
        }
        if (!ok) s.toast(d.tag != null ? "There's already a tag there" : "There's already a key there");
      }
      return setState(() {});
    }
    if (_downAt != null && (e.localPosition - _downAt!).distance > 6) return; // that was a scroll
    final c = _cellAt(e.localPosition, rows, cw, rh);
    if (c == null) return;
    s.goTo(c.f);
    switch (c.row.kind) {
      case _Kind.tags:
        s.selTag = s.p.tags.where((t) => t.frame == c.f).firstOrNull?.id;
      case _Kind.layer:
        s.activeLayer = c.row.layer!.id;
      case _Kind.object:
        final o = c.row.obj!;
        if (s.editable(o) && !s.sel.contains(o.id)) s.select({o.id});
        if (s.drawing && o.isDraw && o.id != s.drawId) s.enterDraw(o);
      case _Kind.header:
        break;
    }
    s.refresh();
  }

  void _doubleTap(Offset local, List<_Row> rows, double cw, double rh) {
    final c = _cellAt(local, rows, cw, rh);
    if (c == null) return;
    if (c.row.kind == _Kind.tags) return s.addTagAt(c.f);
    final o = c.row.obj;
    if (o == null || !s.editable(o)) return;
    if (o.isDraw) {
      s.goTo(c.f);
      return s.enterDraw(o);
    }
    s.setKey(o, c.f, o.kf.containsKey(c.f) ? null : s.at(o, c.f).rounded());
  }

  void _menu(Offset global, Offset local, List<_Row> rows, double cw, double rh) {
    final c = _cellAt(local, rows, cw, rh);
    if (c == null) return;
    s.goTo(c.f);
    final f = c.f, items = <MenuItem>[];
    final o = c.row.obj;
    if (o != null && s.editable(o)) {
      s.select({o.id});
      final has = o.keys.containsKey(f);
      if (o.isDraw) {
        items.add(MenuItem('Draw on this frame', icon: Icons.edit, action: () => s.enterDraw(o)));
        if (has) {
          items.add(MenuItem('Copy drawing', icon: Icons.copy, action: () => s.clip = o.frames[f]));
          items.add(MenuItem('Delete drawing', icon: Icons.delete_outline, action: () => s.setKey(o, f, null)));
        }
        if (s.clip is List<int>) items.add(MenuItem('Paste drawing here', icon: Icons.content_paste, action: () => s.setKey(o, f, s.clip)));
      } else {
        if (has) {
          items.add(MenuItem('Copy key', icon: Icons.copy, action: () => s.clip = o.kf[f]));
          items.add(MenuItem('Delete key', icon: Icons.delete_outline, enabled: o.kf.length > 1, action: () => s.setKey(o, f, null)));
        } else {
          items.add(MenuItem('Add key here', icon: Icons.add, action: () => s.setKey(o, f, s.at(o, f).rounded())));
        }
        if (s.clip is KeyFrame) items.add(MenuItem('Paste key here', icon: Icons.content_paste, action: () => s.setKey(o, f, s.clip)));
        final a = tweenStart(o.kf, f);
        if (a != null) {
          final cur = o.kf[a]!.e;
          items.addAll([
            const MenuItem.divider(),
            const MenuItem.header('Easing for this tween'),
            MenuItem('Use the default', checked: cur == null, action: () => s.setTweenEase(o, a, null)),
            for (final (id, label) in easeNames) MenuItem(label, checked: cur == id, action: () => s.setTweenEase(o, a, id)),
          ]);
        }
      }
      items.add(const MenuItem.divider());
    }
    if (c.row.kind == _Kind.tags) {
      final t = s.p.tags.where((t) => t.frame == f).firstOrNull;
      if (t != null) {
        items.add(MenuItem('Rename tag', icon: Icons.edit_outlined, action: () async {
          final n = await askName(context, 'Tag name', t.name);
          if (n != null) s.editTag(t, name: n);
        }));
        items.add(MenuItem('Delete tag', icon: Icons.delete_outline, action: () => s.deleteTag(t.id)));
      } else {
        items.add(MenuItem('Add tag here', icon: Icons.flag_outlined, action: () => s.addTagAt(f)));
      }
      items.add(const MenuItem.divider());
    }
    items.add(MenuItem('Insert a frame here', icon: Icons.add_box_outlined, action: () => s.insertFrame(f)));
    items.add(MenuItem('Delete this frame', icon: Icons.indeterminate_check_box_outlined, action: () => s.deleteFrame(f)));
    showMenuAt(context, global, items);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final wide = isWide(context);
    final cw = wide ? 22.0 : 30.0, rh = wide ? 26.0 : 36.0, nameW = wide ? 160.0 : 96.0;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final rows = _rows();
        return LayoutBuilder(builder: (context, box) {
          final view = box.maxWidth - nameW;
          WidgetsBinding.instance.addPostFrameCallback((_) => _keepVisible(cw, view));
          return SingleChildScrollView(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: nameW, child: Column(children: [for (final r in rows) _name(r, rh, cs)])),
              Expanded(
                child: Scrollbar(
                  controller: _h,
                  child: SingleChildScrollView(
                    controller: _h,
                    scrollDirection: Axis.horizontal,
                    physics: _drag != null ? const NeverScrollableScrollPhysics() : null,
                    child: Listener(
                      onPointerDown: (e) => setState(() => _down(e, rows, cw, rh)),
                      onPointerMove: (e) => _move(e, cw),
                      onPointerUp: (e) => _up(e, rows, cw, rh),
                      onPointerSignal: (e) {
                        // Mouse wheel scrolls the timeline sideways.
                        if (e is PointerScrollEvent && _h.hasClients) {
                          _h.jumpTo((_h.offset + e.scrollDelta.dy + e.scrollDelta.dx).clamp(0, _h.position.maxScrollExtent));
                        }
                      },
                      child: GestureDetector(
                        onDoubleTapDown: (d) => _doubleTap(d.localPosition, rows, cw, rh),
                        onDoubleTap: () {},
                        onSecondaryTapDown: (d) => _menu(d.globalPosition, d.localPosition, rows, cw, rh),
                        onLongPressStart: (d) => _menu(d.globalPosition, d.localPosition, rows, cw, rh),
                        child: AnimatedBuilder(
                          animation: _h,
                          builder: (context, _) => CustomPaint(
                            size: Size(app.p.frames * cw, rows.length * rh),
                            painter: _GridPainter(app, rows, cw, rh, _h.hasClients ? _h.offset : 0, view, _drag, cs),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          );
        });
      },
    );
  }

  Widget _name(_Row r, double rh, ColorScheme cs) {
    final text = Theme.of(context).textTheme.bodySmall!;
    Widget box(Widget child, {Color? bg, VoidCallback? onTap}) => InkWell(
          onTap: onTap,
          child: Container(
            height: rh,
            color: bg,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: null,
            alignment: Alignment.centerLeft,
            child: child,
          ),
        );
    switch (r.kind) {
      case _Kind.header:
        return box(const SizedBox());
      case _Kind.tags:
        return box(Row(children: [Icon(Icons.flag_outlined, size: 14, color: cs.primary), const SizedBox(width: 6), Text('Tags', style: text)]));
      case _Kind.layer:
        final l = r.layer!;
        return box(
          bg: cs.surfaceContainerHighest.withValues(alpha: 0.5),
          onTap: () => s.activeLayer = l.id,
          Row(children: [
            Icon(l.lock ? Icons.lock_outline : Icons.layers_outlined, size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(child: Text(l.name, overflow: TextOverflow.ellipsis, style: text.copyWith(fontWeight: FontWeight.w600, color: l.id == s.activeLayer ? cs.primary : null))),
            if (!l.vis) Icon(Icons.visibility_off_outlined, size: 14, color: cs.onSurfaceVariant),
          ]),
        );
      case _Kind.object:
        final o = r.obj!;
        return box(
          onTap: () {
            if (s.editable(o)) s.select({o.id});
          },
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Row(children: [
              if (o.isDraw) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.edit, size: 12, color: cs.onSurfaceVariant)),
              Expanded(child: Text(o.name, overflow: TextOverflow.ellipsis, style: text.copyWith(color: s.sel.contains(o.id) ? cs.primary : (r.layer!.vis ? null : cs.outline)))),
            ]),
          ),
        );
    }
  }
}

class _GridPainter extends CustomPainter {
  final AppState s;
  final List<_Row> rows;
  final double cw, rh, offset, view;
  final _KeyDrag? drag;
  final ColorScheme cs;
  _GridPainter(this.s, this.rows, this.cw, this.rh, this.offset, this.view, this.drag, this.cs);

  @override
  void paint(Canvas c, Size size) {
    final F = s.p.frames;
    final first = math.max(0, offset ~/ cw - 2), last = math.min(F - 1, (offset + view) ~/ cw + 2);
    final line = Paint()..color = cs.outlineVariant.withValues(alpha: 0.6);
    final curPaint = Paint()..color = Colors.amber.withValues(alpha: 0.28);
    final tween = Paint()..color = cs.primaryContainer.withValues(alpha: 0.7);
    final layerBg = Paint()..color = cs.surfaceContainerHighest.withValues(alpha: 0.5);
    final dropPaint = Paint()..color = cs.primary.withValues(alpha: 0.35);
    final keyPaint = Paint()..color = cs.primary;
    final label = TextStyle(fontSize: 10, color: cs.onSurfaceVariant);
    final sel = s.tag(s.selTag);
    int? secEnd;
    if (sel != null) {
      final nxt = s.p.tags.where((t) => t.frame > sel.frame).map((t) => t.frame).fold<int?>(null, (m, v) => m == null || v < m ? v : m);
      secEnd = (nxt ?? F) - 1;
    }
    Rect cell(int f, int r) => Rect.fromLTWH(f * cw, r * rh, cw, rh);
    final dropFrames = drag != null && drag!.moved ? {for (final k in drag!.keys) k + drag!.delta} : const <int>{};

    for (final (r, row) in rows.indexed) {
      final y = r * rh;
      if (row.kind == _Kind.layer) c.drawRect(Rect.fromLTRB(first * cw, y, (last + 1) * cw, y + rh), layerBg);
      Map<int, Object>? keys;
      int a = 0, b = 0;
      if (row.kind == _Kind.object) {
        keys = row.obj!.keys;
        final ks = sortedKeys(keys);
        if (ks.isNotEmpty) {
          a = ks.first;
          b = row.obj!.isDraw ? F : ks.last;
        }
      }
      for (var f = first; f <= last; f++) {
        final rect = cell(f, r);
        if (f == s.cur) {
          c.drawRect(rect, curPaint);
        } else if (keys != null && keys.isNotEmpty && f > a && f < b) {
          c.drawRect(rect, tween);
        } else if (row.kind == _Kind.tags && sel != null && f >= sel.frame && f <= secEnd!) {
          c.drawRect(rect, tween);
        }
        final isDropRow = drag != null && ((drag!.tag != null && row.kind == _Kind.tags) || (row.obj != null && drag!.obj == row.obj!.id));
        if (isDropRow && dropFrames.contains(f)) c.drawRect(rect, dropPaint);
        c.drawLine(rect.topLeft, rect.bottomLeft, line);
        if (keys != null && keys.containsKey(f)) {
          final ctr = rect.center;
          if (row.obj!.isDraw) {
            c.drawCircle(ctr, 4.5, keyPaint);
          } else {
            final dia = Path()
              ..moveTo(ctr.dx, ctr.dy - 5)
              ..lineTo(ctr.dx + 5, ctr.dy)
              ..lineTo(ctr.dx, ctr.dy + 5)
              ..lineTo(ctr.dx - 5, ctr.dy)
              ..close();
            final eased = (keys[f] as KeyFrame).e != null;
            c.drawPath(dia, eased ? (Paint()..color = cs.surface) : keyPaint);
            if (eased) {
              c.drawPath(dia, Paint()
                ..color = cs.primary
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2);
            }
          }
        }
        if (row.kind == _Kind.header && (f == 0 || (f + 1) % (cw < 25 ? 6 : 5) == 0)) _text(c, '${f + 1}', Offset(rect.left + 2, y + 6), label);
      }
      if (row.kind == _Kind.tags) {
        for (final t in s.p.tags) {
          if (t.frame < first - 20 || t.frame > last) continue;
          _text(c, '⚑ ${t.name}', Offset(t.frame * cw + 3, y + 6), label.copyWith(color: t.id == s.selTag ? cs.primary : cs.onSurface, fontWeight: t.id == s.selTag ? FontWeight.w600 : null));
        }
      }
      c.drawLine(Offset(first * cw, y + rh), Offset((last + 1) * cw, y + rh), line);
    }
  }

  void _text(Canvas c, String t, Offset at, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: t, style: style), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, at);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
