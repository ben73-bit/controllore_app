import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../services/app_preferences.dart';

/// Avatar utente riutilizzabile: mostra l'immagine profilo se presente,
/// altrimenti l'icona generica [Icons.person].
class UserAvatar extends StatelessWidget {
  final double radius;
  final double? iconSize;
  final Color? backgroundColor;
  final Color? iconColor;

  const UserAvatar({
    super.key,
    this.radius = 20,
    this.iconSize,
    this.backgroundColor,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveBg =
        backgroundColor ?? colorScheme.primary.withValues(alpha: 0.12);
    final effectiveIconColor = iconColor ?? colorScheme.primary;
    final effectiveIconSize = iconSize ?? radius * 1.1;

    return ValueListenableBuilder<Uint8List?>(
      valueListenable: AppPreferences.instance.avatarBytesNotifier,
      builder: (context, avatarBytes, _) {
        if (avatarBytes != null && avatarBytes.isNotEmpty) {
          return CircleAvatar(
            radius: radius,
            backgroundColor: effectiveBg,
            backgroundImage: MemoryImage(avatarBytes),
          );
        }

        return CircleAvatar(
          radius: radius,
          backgroundColor: effectiveBg,
          child: Icon(
            Icons.person,
            color: effectiveIconColor,
            size: effectiveIconSize,
          ),
        );
      },
    );
  }
}
