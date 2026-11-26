// The two layouts: desktop (menu bar, docked panels, full-width timeline) and phone (big stage, tabbed panel, bottom navigation).
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'common.dart';
import 'maker.dart';
import 'panels.dart';
import 'stage.dart';
import 'timeline.dart';

/// Picks the layout, shows messages, and handles keyboard shortcuts.
class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _seen = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.app;
    s.removeListener(_toast);
    s.addListener(_toast);
  }

  void _toast() {
    final s = context.app;
    if (s.messageId == _seen || s.message == null) return;
    _seen = s.messageId;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s.message!), duration: const Duration(seconds: 3), behavior: SnackBarBehavior.floating));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.app;
    bool anim() => s.view == 'anim';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () => undoAny(context),
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () => redoAny(context),
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): () => redoAny(context),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => saveProject(context),
        const SingleActivator(LogicalKeyboardKey.space): () => anim() ? s.playOrPause() : null,
        const SingleActivator(LogicalKeyboardKey.comma): () => anim() ? s.goTo(s.cur - 1) : null,
        const SingleActivator(LogicalKeyboardKey.period): () => anim() ? s.goTo(s.cur + 1) : null,
        const SingleActivator(LogicalKeyboardKey.delete): () => anim() ? s.deleteSelection() : null,
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): () {
          if (anim() && s.sel.length == 1) s.duplicate(s.obj(s.sel.first)!);
        },
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
          listenable: s,
          builder: (context, _) => isWide(context) ? const DesktopShell() : const PhoneShell(),
        ),
      ),
    );
  }
}

// ---------------- Desktop ----------------

class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});
  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  double? _zoom;
  bool _assetsOpen = true;

  @override
  Widget build(BuildContext context) {
    final s = context.app;
    final cs = Theme.of(context).colorScheme;
    final anim = s.view == 'anim';
    return Scaffold(
      body: Column(children: [
        _menuRow(context),
        const Divider(height: 1),
        if (anim) _toolbar(context),
        if (anim) const Divider(height: 1),
        Expanded(
          child: Row(children: [
            if (_assetsOpen) ...[
              SizedBox(width: 220, child: Column(children: [
                _panelTitle(context, 'Assets', trailing: Tool(Icons.first_page, 'Hide assets', () => setState(() => _assetsOpen = false), size: 30)),
                const Expanded(child: AssetLibrary()),
              ])),
              const VerticalDivider(width: 1),
            ] else
              Padding(padding: const EdgeInsets.all(6), child: Tool(Icons.last_page, 'Show assets', () => setState(() => _assetsOpen = true), size: 30)),
            Expanded(
              child: Container(
                color: cs.surfaceContainerLow,
                child: anim
                    ? Column(children: [
                        if (s.drawing) const DrawBar(),
                        Expanded(child: Padding(padding: const EdgeInsets.all(16), child: StageView(zoom: _zoom))),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Row(children: [
                            Text('640 × 360 · ${s.p.fps} fps', style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text('Space play · , . step · Ctrl+Z undo · right-click for more',
                                  textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                            ),
                          ]),
                        ),
                      ])
                    : const Row(children: [Padding(padding: EdgeInsets.all(10), child: MakerTools()), Expanded(child: MakerCanvas())]),
              ),
            ),
            const VerticalDivider(width: 1),
            SizedBox(
              width: 290,
              child: anim
                  ? DefaultTabController(
                      length: 2,
                      child: Column(children: [
                        const TabBar(tabs: [Tab(text: 'Properties'), Tab(text: 'Layers')]),
                        const Expanded(child: TabBarView(children: [Inspector(), SceneLayers()])),
                      ]),
                    )
                  : const MakerPanel(),
            ),
          ]),
        ),
        if (anim) ...[
          const Divider(height: 1),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: TransportBar()),
          const Divider(height: 1),
          const SizedBox(height: 210, child: TimelineView()),
        ],
      ]),
    );
  }

  Widget _panelTitle(BuildContext context, String t, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 0),
        child: Row(children: [Text(t, style: Theme.of(context).textTheme.titleSmall), const Spacer(), ?trailing]),
      );

  Widget _menuRow(BuildContext context) {
    final s = context.app;
    MenuItemButton item(String label, VoidCallback? onTap, {IconData? icon, MenuSerializableShortcut? key}) =>
        MenuItemButton(onPressed: onTap, leadingIcon: icon == null ? null : Icon(icon, size: 18), shortcut: key, child: Text(label));
    return Row(children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('Mooseman', style: Theme.of(context).textTheme.titleSmall)),
      MenuBar(
        style: const MenuStyle(elevation: WidgetStatePropertyAll(0), backgroundColor: WidgetStatePropertyAll(Colors.transparent)),
        children: [
          SubmenuButton(menuChildren: [
            item('New project', () => newProject(context), icon: Icons.note_add_outlined),
            item('Open project…', () => openProject(context), icon: Icons.folder_open_outlined),
            item('Save project…', () => saveProject(context), icon: Icons.save_outlined, key: const SingleActivator(LogicalKeyboardKey.keyS, control: true)),
            const Divider(),
            item('Export GIF…', () => exportAnimation(context), icon: Icons.movie_outlined),
          ], child: const Text('File')),
          SubmenuButton(menuChildren: [
            item('Undo', () => undoAny(context), icon: Icons.undo, key: const SingleActivator(LogicalKeyboardKey.keyZ, control: true)),
            item('Redo', () => redoAny(context), icon: Icons.redo, key: const SingleActivator(LogicalKeyboardKey.keyY, control: true)),
            const Divider(),
            item('Duplicate', s.sel.length == 1 ? () => s.duplicate(s.obj(s.sel.first)!) : null, icon: Icons.copy, key: const SingleActivator(LogicalKeyboardKey.keyD, control: true)),
            item('Delete', s.sel.isEmpty ? null : s.deleteSelection, icon: Icons.delete_outline, key: const SingleActivator(LogicalKeyboardKey.delete)),
            item(s.group == null ? 'Group selection' : 'Ungroup', s.toggleGroup, icon: Icons.link),
          ], child: const Text('Edit')),
          SubmenuButton(menuChildren: [
            item('Fit stage', () => setState(() => _zoom = null)),
            for (final z in [0.5, 1.0, 2.0]) item('Zoom ${(z * 100).round()}%', () => setState(() => _zoom = z)),
            const Divider(),
            item(_assetsOpen ? 'Hide assets' : 'Show assets', () => setState(() => _assetsOpen = !_assetsOpen)),
          ], child: const Text('View')),
          SubmenuButton(menuChildren: [
            item('Image…', () => importInto(context, background: false), icon: Icons.add_photo_alternate_outlined),
            item('Background image…', () => importInto(context, background: true), icon: Icons.wallpaper),
            item('Drawing (draw frames)', () {
              s.view = 'anim';
              s.startDrawing();
            }, icon: Icons.edit),
            item('Tag at this frame', () => s.addTagAt(s.cur), icon: Icons.flag_outlined),
            item('Layer', s.addLayer, icon: Icons.layers_outlined),
          ], child: const Text('Insert')),
          SubmenuButton(menuChildren: [
            item('About Mooseman', () => showAboutDialog(context: context, applicationName: 'Mooseman', applicationVersion: '0.1.0', applicationLegalese: 'A lightweight animation app.')),
          ], child: const Text('Help')),
        ],
      ),
      const Spacer(),
      SegmentedButton<String>(
        segments: const [ButtonSegment(value: 'anim', label: Text('Animate'), icon: Icon(Icons.movie_outlined)), ButtonSegment(value: 'assets', label: Text('Asset maker'), icon: Icon(Icons.brush_outlined))],
        selected: {s.view},
        showSelectedIcon: false,
        onSelectionChanged: (v) {
          s.stop();
          s.exitDraw();
          s.view = v.first;
          s.refresh();
        },
      ),
      const Spacer(),
      Tool(Icons.undo, 'Undo (Ctrl+Z)', () => undoAny(context)),
      Tool(Icons.redo, 'Redo (Ctrl+Y)', () => redoAny(context)),
      const SizedBox(width: 8),
      Padding(
        padding: const EdgeInsets.only(right: 10),
        child: FilledButton.tonalIcon(onPressed: () => exportAnimation(context), icon: const Icon(Icons.movie_outlined, size: 18), label: const Text('Export')),
      ),
    ]);
  }

  Widget _toolbar(BuildContext context) {
    final s = context.app;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        Tool(Icons.near_me_outlined, 'Select and move', () => s.exitDraw(), on: !s.drawing),
        Tool(Icons.edit, 'Draw frames', () => s.drawing ? s.exitDraw() : s.startDrawing(), on: s.drawing),
        Tool(Icons.link, 'Group selection', s.toggleGroup, on: s.group != null),
        Tool(Icons.flag_outlined, 'Add a tag at this frame', () => s.addTagAt(s.cur)),
        Tool(Icons.delete_outline, 'Delete selection (Del)', s.deleteSelection),
        const Spacer(),
        Text('Zoom', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 6),
        DropdownButton<double?>(
          value: _zoom,
          underline: const SizedBox(),
          items: const [DropdownMenuItem(value: null, child: Text('Fit')), DropdownMenuItem(value: 0.5, child: Text('50%')), DropdownMenuItem(value: 1.0, child: Text('100%')), DropdownMenuItem(value: 2.0, child: Text('200%'))],
          onChanged: (v) => setState(() => _zoom = v),
        ),
      ]),
    );
  }
}

// ---------------- Phone ----------------

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key});
  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  bool _library = false;

  @override
  Widget build(BuildContext context) {
    final s = context.app;
    final page = _library ? 2 : (s.view == 'anim' ? 0 : 1);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mooseman'),
        actions: [
          IconButton(tooltip: 'Undo', onPressed: () => undoAny(context), icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Redo', onPressed: () => redoAny(context), icon: const Icon(Icons.redo)),
          IconButton(tooltip: 'Export GIF', onPressed: () => exportAnimation(context), icon: const Icon(Icons.ios_share)),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(children: [
            const ListTile(title: Text('Project')),
            ListTile(leading: const Icon(Icons.note_add_outlined), title: const Text('New project'), onTap: () => _closeThen(context, () => newProject(context))),
            ListTile(leading: const Icon(Icons.folder_open_outlined), title: const Text('Open project'), onTap: () => _closeThen(context, () => openProject(context))),
            ListTile(leading: const Icon(Icons.save_outlined), title: const Text('Save project'), onTap: () => _closeThen(context, () => saveProject(context))),
            ListTile(leading: const Icon(Icons.movie_outlined), title: const Text('Export GIF'), onTap: () => _closeThen(context, () => exportAnimation(context))),
          ]),
        ),
      ),
      body: SafeArea(
        child: switch (page) {
          0 => _animate(context),
          1 => _maker(context),
          _ => AssetLibrary(grid: true, onUsed: () => setState(() => _library = false)),
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page,
        onDestinationSelected: (i) {
          s.stop();
          s.exitDraw();
          setState(() => _library = i == 2);
          if (i < 2) s.view = i == 0 ? 'anim' : 'assets';
          s.refresh();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.movie_outlined), label: 'Animate'),
          NavigationDestination(icon: Icon(Icons.brush_outlined), label: 'Asset maker'),
          NavigationDestination(icon: Icon(Icons.collections_outlined), label: 'Assets'),
        ],
      ),
    );
  }

  void _closeThen(BuildContext context, VoidCallback f) {
    Navigator.pop(context);
    f();
  }

  Widget _animate(BuildContext context) {
    final s = context.app;
    return Column(children: [
      if (s.drawing) const DrawBar(),
      AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(children: [
          const Positioned.fill(child: Padding(padding: EdgeInsets.all(8), child: StageView())),
          Positioned(
            right: 14,
            bottom: 14,
            child: Material(
              elevation: 2,
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Row(children: [
                  Tool(Icons.near_me_outlined, 'Select', () => s.exitDraw(), on: !s.drawing, size: 40),
                  Tool(Icons.edit, 'Draw frames', () => s.drawing ? s.exitDraw() : s.startDrawing(), on: s.drawing, size: 40),
                  Tool(Icons.more_horiz, 'More', () => _more(context), size: 40),
                ]),
              ),
            ),
          ),
        ]),
      ),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: TransportBar(big: true)),
      const Divider(height: 1),
      const Expanded(
        child: DefaultTabController(
          length: 3,
          child: Column(children: [
            TabBar(tabs: [Tab(text: 'Timeline'), Tab(text: 'Layers'), Tab(text: 'Edit')]),
            Expanded(child: TabBarView(physics: NeverScrollableScrollPhysics(), children: [TimelineView(), SceneLayers(), Inspector()])),
          ]),
        ),
      ),
    ]);
  }

  void _more(BuildContext context) {
    final s = context.app;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.add_photo_alternate_outlined), title: const Text('Import image'), onTap: () => _closeThen(c, () => importInto(context, background: false))),
          ListTile(leading: const Icon(Icons.wallpaper), title: const Text('Import background'), onTap: () => _closeThen(c, () => importInto(context, background: true))),
          ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Add a tag at this frame'), onTap: () => _closeThen(c, () => s.addTagAt(s.cur))),
          ListTile(leading: const Icon(Icons.link), title: Text(s.group == null ? 'Group selection' : 'Ungroup'), onTap: () => _closeThen(c, s.toggleGroup)),
          if (s.sel.length == 1) ListTile(leading: const Icon(Icons.copy), title: const Text('Duplicate'), onTap: () => _closeThen(c, () => s.duplicate(s.obj(s.sel.first)!))),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete selection'), onTap: () => _closeThen(c, s.deleteSelection)),
        ]),
      ),
    );
  }

  Widget _maker(BuildContext context) => Column(children: [
        const Expanded(flex: 5, child: MakerCanvas()),
        const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: SingleChildScrollView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: 8), child: MakerTools(direction: Axis.horizontal))),
        const Divider(height: 1),
        const Expanded(flex: 4, child: MakerPanel()),
      ]);
}
