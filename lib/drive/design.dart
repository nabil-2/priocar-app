import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keep an identical hierarchy in daylight and at night. Resolve these from
/// the local theme so sheets and dialogs follow the same contrast rules.
extension DriveColors on BuildContext {
  ColorScheme get _scheme => Theme.of(this).colorScheme;
  bool get night => _scheme.brightness == Brightness.dark;
  Color get ink => _scheme.surface;
  Color get surface => _scheme.surfaceContainer;
  Color get raisedSurface => _scheme.surfaceContainerHigh;
  Color get muted => _scheme.onSurfaceVariant;
  Color get accent => _scheme.primary;
  Color get primaryText => _scheme.onSurface;
  Color get hairline => _scheme.outlineVariant;
  Color get gold => night ? const Color(0xffffd080) : const Color(0xff8a5000);
  Color get signalGreen =>
      night ? const Color(0xff64e4ad) : const Color(0xff00684d);
  Color get signalRed =>
      night ? const Color(0xffff9189) : const Color(0xffb52330);
  Color get panel => night ? ink : surface;
}

ThemeData driveTheme([Brightness brightness = Brightness.light]) {
  final dark = brightness == Brightness.dark;
  final ink = dark ? const Color(0xff10151d) : const Color(0xfff3f5f8);
  final surface = dark ? const Color(0xff1b2431) : Colors.white;
  final raisedSurface = dark
      ? const Color(0xff273344)
      : const Color(0xffe6edf5);
  final muted = dark ? const Color(0xffabb9ca) : const Color(0xff506078);
  final accent = dark ? const Color(0xff91c5ff) : const Color(0xff075bc9);
  final primaryText = dark ? const Color(0xfff3f6fb) : const Color(0xff122033);
  final hairline = dark ? const Color(0xff313d4d) : const Color(0xffd9e1eb);
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff246fe8),
        brightness: brightness,
      ).copyWith(
        primary: accent,
        onPrimary: dark ? const Color(0xff002f5c) : Colors.white,
        primaryContainer: dark
            ? const Color(0xff1c3e63)
            : const Color(0xffdeebff),
        onPrimaryContainer: dark
            ? const Color(0xffdaebff)
            : const Color(0xff07386e),
        secondary: accent,
        secondaryContainer: dark
            ? const Color(0xff224368)
            : const Color(0xffe2efff),
        onSecondaryContainer: dark
            ? const Color(0xffe6f0ff)
            : const Color(0xff09386c),
        surface: ink,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: raisedSurface,
        surfaceContainerHighest: raisedSurface,
        surfaceTint: Colors.transparent,
        onSurface: primaryText,
        onSurfaceVariant: muted,
        outline: dark ? const Color(0xff66788d) : const Color(0xff71819a),
        outlineVariant: hairline,
        error: dark ? const Color(0xffff9189) : const Color(0xffb52330),
      );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final type = base.textTheme;
  const controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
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
    appBarTheme: AppBarTheme(
      centerTitle: false,
      titleSpacing: 4,
      backgroundColor: ink,
      foregroundColor: primaryText,
      scrolledUnderElevation: 0,
      systemOverlayStyle: dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      titleTextStyle: TextStyle(
        color: primaryText,
        fontSize: 21,
        fontWeight: FontWeight.w600,
        letterSpacing: -.35,
      ),
    ),
    iconTheme: IconThemeData(color: muted, size: 23),
    dividerTheme: DividerThemeData(color: hairline, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(
      titleTextStyle: TextStyle(
        color: primaryText,
        fontWeight: FontWeight.w500,
        fontSize: 16,
      ),
      iconColor: muted,
      subtitleTextStyle: TextStyle(color: muted, fontSize: 14, height: 1.35),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      horizontalTitleGap: 12,
      minLeadingWidth: 24,
    ),
    cardTheme: CardThemeData(
      color: surface,
      shape: shape,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      modalBackgroundColor: surface,
      shape: const RoundedRectangleBorder(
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
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      hintStyle: TextStyle(color: muted, fontSize: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        borderSide: BorderSide(color: hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        borderSide: BorderSide(color: accent, width: 2),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: dark ? raisedSurface : surface,
      shape: shape,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: dark ? const Color(0xffe3ecf7) : const Color(0xff172335),
      contentTextStyle: TextStyle(color: ink, fontWeight: FontWeight.w500),
      actionTextColor: dark ? const Color(0xff154e96) : const Color(0xffaad4ff),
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
    color: context.surface,
    borderRadius: BorderRadius.circular(16),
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
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14,
          color: context.muted,
        ),
      ),
    ),
  );
}
