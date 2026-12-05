import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

ThemeData famNestTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff52796f),
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xffa2c7b5) : const Color(0xff426d5f),
        surface: dark ? const Color(0xff1c2520) : Colors.white,
        surfaceContainerLowest: dark
            ? const Color(0xff141e19)
            : const Color(0xfff7f9f5),
        surfaceContainerLow: dark
            ? const Color(0xff26342c)
            : const Color(0xffedf2ed),
        outlineVariant: dark
            ? const Color(0xff3b5044)
            : const Color(0xffdde7de),
      );
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: colors.outlineVariant),
  );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surfaceContainerLowest,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontWeight: FontWeight.w700,
        fontSize: 19,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.primaryContainer,
      height: 70,
    ),
    cardTheme: CardThemeData(
      margin: const EdgeInsets.symmetric(vertical: 5),
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      border: outline,
      enabledBorder: outline,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}

String scopedRoute(String path, {String? family, String? view}) => Uri(
  path: path,
  queryParameters: family == null && view == null
      ? null
      : {'family': ?family, 'view': ?view},
).toString();

class NestMark extends StatelessWidget {
  const NestMark({super.key, this.icon = Icons.home_outlined, this.size = 42});
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.primaryContainer,
        borderRadius: BorderRadius.circular(size / 3),
      ),
      child: Icon(icon, color: color.onPrimaryContainer, size: size * .48),
    );
  }
}

class NestHeader extends StatelessWidget {
  const NestHeader({
    super.key,
    required this.title,
    required this.icon,
    this.detail,
  });
  final String title;
  final IconData icon;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 5, bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NestMark(icon: icon, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class NestNavigation extends StatelessWidget {
  const NestNavigation({super.key, required this.index, this.family});
  final int index;
  final String? family;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: index,
    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home_rounded),
        label: 'Overview',
      ),
      NavigationDestination(icon: Icon(Icons.task_alt), label: 'Tasks'),
      NavigationDestination(
        icon: Icon(Icons.shopping_cart_outlined),
        label: 'Shopping',
      ),
      NavigationDestination(
        icon: Icon(Icons.calendar_month_outlined),
        label: 'Calendar',
      ),
      NavigationDestination(icon: Icon(Icons.folder_outlined), label: 'Vault'),
    ],
    onDestinationSelected: (value) {
      if (value == index) return;
      context.go(switch (value) {
        0 => scopedRoute('/home', family: family),
        1 => scopedRoute('/workspace', family: family, view: 'tasks'),
        2 => scopedRoute('/workspace', family: family, view: 'shopping'),
        3 => scopedRoute('/workspace', family: family, view: 'calendar'),
        _ => scopedRoute('/records', family: family),
      });
    },
  );
}
