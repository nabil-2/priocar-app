import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const ink = Color(0xff10151d);
const surface = Color(0xff1b2431);
const raisedSurface = Color(0xff273344);
const muted = Color(0xffabb9ca);
const accent = Color(0xff91c5ff);
const gold = Color(0xffffd080);
const signalGreen = Color(0xff64e4ad);
const signalRed = Color(0xffff9189);
const primaryText = Color(0xfff3f6fb);
const hairline = Color(0xff313d4d);

ThemeData driveTheme() {
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff246fe8),
        brightness: Brightness.dark,
      ).copyWith(
        primary: accent,
        onPrimary: const Color(0xff002f5c),
        primaryContainer: const Color(0xff1c3e63),
        onPrimaryContainer: const Color(0xffdaebff),
        secondary: accent,
        secondaryContainer: const Color(0xff224368),
        onSecondaryContainer: const Color(0xffe6f0ff),
        surface: ink,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: raisedSurface,
        surfaceContainerHighest: raisedSurface,
        surfaceTint: Colors.transparent,
        onSurface: primaryText,
        onSurfaceVariant: muted,
        outline: const Color(0xff66788d),
        outlineVariant: hairline,
        error: signalRed,
      );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final type = base.textTheme;
  const controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(14)),
  );
  return base.copyWith(
    scaffoldBackgroundColor: ink,
    textTheme: type.copyWith(
      titleLarge: type.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -.45,
      ),
      titleMedium: type.titleMedium?.copyWith(
        fontWeight: FontWeight.w500,
        letterSpacing: -.1,
      ),
      bodyLarge: type.bodyLarge?.copyWith(letterSpacing: 0),
      bodyMedium: type.bodyMedium?.copyWith(letterSpacing: 0, height: 1.4),
      labelLarge: type.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
    ),
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      titleSpacing: 4,
      backgroundColor: ink,
      foregroundColor: primaryText,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: TextStyle(
        color: primaryText,
        fontSize: 21,
        fontWeight: FontWeight.w600,
        letterSpacing: -.35,
      ),
    ),
    iconTheme: const IconThemeData(color: muted, size: 23),
    dividerTheme: const DividerThemeData(
      color: hairline,
      space: 1,
      thickness: 1,
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(
        color: primaryText,
        fontWeight: FontWeight.w500,
        fontSize: 16,
      ),
      iconColor: muted,
      subtitleTextStyle: TextStyle(color: muted, fontSize: 14, height: 1.35),
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
      horizontalTitleGap: 12,
      minLeadingWidth: 24,
    ),
    cardTheme: const CardThemeData(
      color: surface,
      shape: shape,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: surface,
      modalBackgroundColor: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
        shape: controlShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: controlShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: controlShape,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: surface,
      hintStyle: TextStyle(color: muted, fontSize: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: accent, width: 2),
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: raisedSurface,
      shape: shape,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xffe3ecf7),
      contentTextStyle: TextStyle(color: ink, fontWeight: FontWeight.w500),
      actionTextColor: Color(0xff154e96),
      behavior: SnackBarBehavior.floating,
      shape: controlShape,
    ),
  );
}

class GroupPanel extends StatelessWidget {
  const GroupPanel({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: surface,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14,
          color: muted,
        ),
      ),
    ),
  );
}
