// Project-level actions used by menus on both layouts.
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/export.dart';
import '../core/model.dart';
import '../core/storage.dart';
import 'common.dart';

Future<void> newProject(BuildContext context) async {
  if (!await confirm(context, 'Start a new project? This clears the scene, the asset library, and the drawing in the Asset maker. Save your project first if you want to keep it.', ok: 'Start new', danger: true)) return;
  if (!context.mounted) return;
  context.app.setProject(Project());
  context.maker.reset(width: 512, height: 512);
  context.app.view = 'anim';
  context.app.toast('New project started');
}

Future<void> openProject(BuildContext context) async {
  final s = context.app;
  final f = await pickOne(FileType.custom, extensions: ['json']);
  if (f == null) return;
  try {
    s.setProject(Project.decode(utf8.decode(f.bytes)));
    s.toast('Project opened');
  } catch (_) {
    s.toast("That file isn't an animation project");
  }
}

Future<void> saveProject(BuildContext context) async {
  final s = context.app;
  try {
    if (await saveBytes('project.mooseman.json', utf8.encode(s.p.encode()), 'application/json')) s.toast('Project saved');
  } catch (_) {
    s.toast("Couldn't save the project");
  }
}

Future<void> exportAnimation(BuildContext context) async {
  final s = context.app;
  s.stop();
  s.exitDraw();
  if (s.p.objects.isEmpty) return s.toast('Add something to the scene first');
  s.toast('Exporting GIF…');
  try {
    final bytes = await exportGif(s);
    if (await saveBytes('animation.gif', bytes, 'image/gif')) s.toast('GIF exported');
  } catch (e) {
    s.toast("Couldn't export: $e");
  }
}

void undoAny(BuildContext context) => context.app.view == 'anim' ? context.app.undo() : context.maker.undo();
void redoAny(BuildContext context) => context.app.view == 'anim' ? context.app.redo() : context.maker.redo();
