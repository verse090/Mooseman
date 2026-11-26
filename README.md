# Mooseman

A lightweight animation app for Windows, Linux, Android and iOS, built with Flutter (native, no web view).

- **Animate:** layers, keyframes with per-tween easing, move/resize/stretch/rotate handles, frame-by-frame drawings with onion skin, timeline tags that loop or jump, right-click menus, GIF export.
- **Asset maker:** layered drawing at any canvas size up to 4096 px, brush, eraser, line, shapes, fill, eyedropper, mirror, reference image, undo/redo.
- Projects autosave. Project files (`.json`) also open in the web prototype.

## Build

Requires Flutter (stable). On Windows, turn on Developer Mode first (`start ms-settings:developers`).

```
flutter pub get
flutter test
flutter run -d windows        # or linux, or an Android device
flutter build apk --release   # Android
```

iOS builds run in GitHub Actions on macOS (`.github/workflows/build.yml`). Every platform's build is attached to the workflow run as a downloadable artifact.
