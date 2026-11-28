import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Gestisce le preferenze locali persistenti dell'app (tema e immagine profilo).
class AppPreferences {
  AppPreferences._();

  static final AppPreferences instance = AppPreferences._();

  static const String _themeModeKey = 'app_theme_mode';
  static const String _avatarKeyPrefix = 'profile_avatar_';
  static const int _maxAvatarDimension = 512;

  final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier<ThemeMode>(
    ThemeMode.system,
  );
  final ValueNotifier<Uint8List?> avatarBytesNotifier =
      ValueNotifier<Uint8List?>(null);

  SharedPreferences? _prefs;
  String? _loadedUserId;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  /// Inizializza tema e avatar salvati all'avvio dell'app.
  Future<void> init({String? userId}) async {
    final prefs = await _getPrefs();

    final savedTheme = prefs.getString(_themeModeKey);
    themeModeNotifier.value = _parseThemeMode(savedTheme);

    await loadAvatarForUser(userId);
  }

  /// Carica l'immagine del profilo salvata per l'utente corrente (o null se assente).
  Future<void> loadAvatarForUser(String? userId) async {
    if (_loadedUserId == userId && _prefs != null) return;
    _loadedUserId = userId;

    if (userId == null || userId.isEmpty) {
      avatarBytesNotifier.value = null;
      return;
    }

    final prefs = await _getPrefs();
    final encoded = prefs.getString('$_avatarKeyPrefix$userId');
    if (encoded == null || encoded.isEmpty) {
      avatarBytesNotifier.value = null;
      return;
    }

    try {
      avatarBytesNotifier.value = base64Decode(encoded);
    } catch (_) {
      avatarBytesNotifier.value = null;
    }
  }

  /// Aggiorna e salva il tema scelto (Light, Dark o Sistema).
  Future<void> setThemeMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    final prefs = await _getPrefs();
    await prefs.setString(_themeModeKey, _serializeThemeMode(mode));
  }

  /// Ridimensiona (se necessario) e salva l'immagine del profilo per l'utente.
  Future<void> setAvatarBytes(
    Uint8List rawBytes, {
    required String userId,
  }) async {
    final processedBytes = await _resizeImageIfNeeded(rawBytes);
    final prefs = await _getPrefs();
    await prefs.setString(
      '$_avatarKeyPrefix$userId',
      base64Encode(processedBytes),
    );
    _loadedUserId = userId;
    avatarBytesNotifier.value = processedBytes;
  }

  /// Rimuove l'immagine del profilo salvata ripristinando l'icona generica.
  Future<void> clearAvatar({required String userId}) async {
    final prefs = await _getPrefs();
    await prefs.remove('$_avatarKeyPrefix$userId');
    _loadedUserId = userId;
    avatarBytesNotifier.value = null;
  }

  Future<Uint8List> _resizeImageIfNeeded(Uint8List rawBytes) async {
    try {
      final codec = await ui.instantiateImageCodec(
        rawBytes,
        targetWidth: _maxAvatarDimension,
      );
      final frame = await codec.getNextFrame();
      final byteData = await frame.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      frame.image.dispose();
      codec.dispose();
      if (byteData != null) {
        return byteData.buffer.asUint8List();
      }
    } catch (e) {
      debugPrint('Ridimensionamento avatar fallito, uso bytes originali: $e');
    }
    return rawBytes;
  }

  ThemeMode _parseThemeMode(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  String _serializeThemeMode(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }
}
