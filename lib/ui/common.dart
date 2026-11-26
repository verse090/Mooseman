// Shared UI pieces: app-wide state access, dialogs, context menus.
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'maker_state.dart';

class Scope extends InheritedWidget {
  final AppState app;
  final MakerState maker;
  const Scope({super.key, required this.app, required this.maker, required super.child});
  static Scope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Scope>()!;
  @override
  bool updateShouldNotify(Scope old) => false;
}

extension ScopeX on BuildContext {
  AppState get app => Scope.of(this).app;
  MakerState get maker => Scope.of(this).maker;
}

/// True when there's room for the desktop layout.
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

Future<bool> confirm(BuildContext context, String message, {String ok = 'OK', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<String?> askName(BuildContext context, String label, String current, {int max = 30}) async {
  final ctl = TextEditingController(text: current)..selection = TextSelection(baseOffset: 0, extentOffset: current.length);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(label),
      content: TextField(controller: ctl, autofocus: true, maxLength: max, onSubmitted: (v) => Navigator.pop(c, v)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Rename')),
      ],
    ),
  );
  final t = r?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// A context-menu entry. Use [MenuItem.divider] and [MenuItem.header] for structure.
class MenuItem {
  final String label;
  final IconData? icon;
  final VoidCallback? action;
  final bool checked, enabled, isDivider, isHeader;
  const MenuItem(this.label, {this.icon, this.action, this.checked = false, this.enabled = true})
      : isDivider = false,
        isHeader = false;
  const MenuItem.divider()
      : label = '', icon = null, action = null, checked = false, enabled = false, isDivider = true, isHeader = false;
  const MenuItem.header(this.label)
      : icon = null, action = null, checked = false, enabled = false, isDivider = false, isHeader = true;
}

/// Opens a menu at a global position (right-click on desktop, long-press on touch).
Future<void> showMenuAt(BuildContext context, Offset global, List<MenuItem> items) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final rect = RelativeRect.fromRect(Rect.fromLTWH(global.dx, global.dy, 1, 1), Offset.zero & overlay.size);
  final picked = await showMenu<int>(
    context: context,
    position: rect,
    items: [
      for (final (i, it) in items.indexed)
        if (it.isDivider)
          const PopupMenuDivider()
        else if (it.isHeader)
          PopupMenuItem<int>(enabled: false, height: 28, child: Text(it.label, style: Theme.of(context).textTheme.labelSmall))
        else
          PopupMenuItem<int>(
            value: i,
            enabled: it.enabled,
            height: isWide(context) ? 36 : 48,
            child: Row(children: [
              Icon(it.checked ? Icons.check : it.icon, size: 18),
              const SizedBox(width: 12),
              Text(it.label),
            ]),
          ),
    ],
  );
  if (picked != null) items[picked].action?.call();
}

/// Small square icon button used in toolbars and lists.
class Tool extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final bool on;
  final double size;
  const Tool(this.icon, this.tip, this.onTap, {super.key, this.on = false, this.size = 36});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tip,
      child: SizedBox(
        width: size,
        height: size,
        child: IconButton(
          padding: EdgeInsets.zero,
          iconSize: size * 0.55,
          onPressed: onTap,
          isSelected: on,
          style: IconButton.styleFrom(
            backgroundColor: on ? cs.primaryContainer : null,
            foregroundColor: on ? cs.onPrimaryContainer : null,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          icon: Icon(icon),
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}
