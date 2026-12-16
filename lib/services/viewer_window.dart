import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart' show Colors;
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:window_manager/window_manager.dart';

/// Picasa Fotoğraf Görüntüleyici'nin imza özelliği:
/// pencere tam ekran, çerçevesiz ve ŞEFFAF olur; fotoğraf masaüstünün
/// (ve açık klasörün) üzerinde, arkası karartılmış şekilde süzülür.
class ViewerWindow {
  static bool get supported => Platform.isWindows;
  static int _depth = 0;
  static bool _wasMax = false;
  static Rect? _bounds;
  static bool get active => _depth > 0;

  static Future<void> init() async {
    if (!supported) return;
    await acrylic.Window.initialize();
    await windowManager.ensureInitialized();
  }

  static Future<void> applyEffect(String bg) async {
    if (!supported) return;
    try {
      switch (bg) {
        case 'acrylic':
          await acrylic.Window.setEffect(
              effect: acrylic.WindowEffect.acrylic, color: const Color(0x55000000), dark: true);
          break;
        case 'black':
          await acrylic.Window.setEffect(effect: acrylic.WindowEffect.disabled);
          break;
        default:
          await acrylic.Window.setEffect(effect: acrylic.WindowEffect.transparent);
      }
    } catch (_) {}
  }

  static Future<void> enter(String bg) async {
    if (!supported) return;
    _depth++;
    if (_depth > 1) return;
    try {
      _wasMax = await windowManager.isMaximized();
      _bounds = await windowManager.getBounds();
      await windowManager.setBackgroundColor(Colors.transparent);
      await applyEffect(bg);
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
      await windowManager.setFullScreen(true);
      await windowManager.focus();
    } catch (_) {}
  }

  static Future<void> exit() async {
    if (!supported || _depth == 0) return;
    _depth--;
    if (_depth > 0) return;
    try {
      await windowManager.setFullScreen(false);
      await acrylic.Window.setEffect(effect: acrylic.WindowEffect.disabled);
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      if (_wasMax) {
        await windowManager.maximize();
      } else if (_bounds != null) {
        await windowManager.setBounds(_bounds!);
      }
    } catch (_) {}
  }

  /// "Birlikte Aç" ile doğrudan görüntüleyici olarak açılış.
  static Future<void> startStandalone(String bg) async {
    if (!supported) return;
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        title: 'Pikselhane',
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
      ),
      () async {
        await applyEffect(bg);
        await windowManager.setFullScreen(true);
        await windowManager.show();
        await windowManager.focus();
      },
    );
  }

  /// Görüntüleyiciden normal kütüphane penceresine geçiş.
  static Future<void> leaveStandalone() async {
    if (!supported) return;
    try {
      await windowManager.setFullScreen(false);
      await acrylic.Window.setEffect(effect: acrylic.WindowEffect.disabled);
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      await windowManager.setSize(const Size(1280, 820));
      await windowManager.center();
    } catch (_) {}
  }

  static Future<void> startNormal() async {
    if (!supported) return;
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        title: 'Pikselhane',
        size: Size(1280, 820),
        minimumSize: Size(820, 560),
        center: true,
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
  }

  static Future<void> close() async {
    if (!supported) {
      exitApp();
      return;
    }
    await windowManager.destroy();
  }

  static void exitApp() => exitProcess();
}

void exitProcess() => exit(0);
