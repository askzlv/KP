import 'package:flutter/material.dart';

import 'api_client.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient();
  await api.load();
  runApp(MusicRentalApp(api: api));
}

class MusicRentalApp extends StatelessWidget {
  const MusicRentalApp({super.key, required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    final base = ColorScheme.fromSeed(
      seedColor: const Color(0xFF016568),
      brightness: Brightness.dark,
    );
    final scheme = base.copyWith(
      primary: const Color(0xFF016568),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFF013F42),
      onPrimaryContainer: const Color(0xFFE6FFFF),
      secondary: const Color(0xFF016568),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFF013F42),
      onSecondaryContainer: Colors.white,
      tertiary: const Color(0xFFB8B8B8),
      onTertiary: Colors.black,
      error: const Color(0xFFFF5A5A),
      onError: Colors.black,
      surface: const Color(0xFF050505),
      onSurface: Colors.white,
      surfaceContainerHighest: const Color(0xFF141414),
      onSurfaceVariant: const Color(0xFF9A9A9A),
      outline: const Color(0xFF3A3A3A),
      outlineVariant: const Color(0xFF262626),
    );
    const radius = Radius.circular(3);
    return MaterialApp(
      title: 'Аренда музыкальных инструментов',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.black,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.black,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: Colors.white,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: const Color(0xFF0D0D0D),
          margin: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(radius),
            side: BorderSide(color: Color(0xFF303030)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0D0D0D),
          labelStyle: const TextStyle(color: Color(0xFF9A9A9A)),
          hintStyle: const TextStyle(color: Color(0xFF6A6A6A)),
          prefixIconColor: const Color(0xFF9A9A9A),
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(radius),
            borderSide: BorderSide(color: Color(0xFF3A3A3A)),
          ),
          enabledBorder: const OutlineInputBorder(
            borderRadius: BorderRadius.all(radius),
            borderSide: BorderSide(color: Color(0xFF3A3A3A)),
          ),
          focusedBorder: const OutlineInputBorder(
            borderRadius: BorderRadius.all(radius),
            borderSide: BorderSide(color: Color(0xFF4FA9AD), width: 1.5),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF016568),
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(radius)),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            side: const BorderSide(color: Color(0xFF8A8A8A)),
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(radius)),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: Color(0xFF016568),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(radius)),
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFF262626),
          space: 1,
          thickness: 1,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.black,
          surfaceTintColor: Colors.transparent,
          indicatorColor: const Color(0xFF013F42),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            return IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? Colors.white
                  : const Color(0xFF7A7A7A),
            );
          }),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            return TextStyle(
              fontSize: 10,
              letterSpacing: 0.8,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w800
                  : FontWeight.w600,
              color: states.contains(WidgetState.selected)
                  ? Colors.white
                  : const Color(0xFF8A8A8A),
            );
          }),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: const Color(0xFF141414),
          contentTextStyle: const TextStyle(color: Colors.white),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(3),
            side: const BorderSide(color: Color(0xFF3A3A3A)),
          ),
        ),
      ),
      home: AuthGate(api: api),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.api});

  final ApiClient api;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    if (widget.api.isLoggedIn) {
      return HomeScreen(api: widget.api, onLogout: _refresh);
    }
    return LoginScreen(api: widget.api, onLoggedIn: _refresh);
  }
}
