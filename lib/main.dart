import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/app_state.dart';
import 'core/db.dart';
import 'core/theme.dart';
import 'services/notification_service.dart';
import 'ui/screens/auth_screens.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/onboarding_screen.dart';

const appVersion = '1.0.0';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDb.open();
  final state = AppState(db);
  FlutterError.onError = (d) {
    FlutterError.presentError(d);
    db.logError(d.exceptionAsString(), d.stack?.toString());
  };
  await state.init();
  try {
    await NotificationService.init();
  } catch (e, st) {
    await db.logError('notifications init: $e', st.toString());
  }
  runZonedGuarded(() => runApp(AmeApp(state: state)),
      (e, st) => db.logError(e.toString(), st.toString()));
}

class AmeApp extends StatelessWidget {
  final AppState state;
  const AmeApp({super.key, required this.state});
  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: ListenableBuilder(
          listenable: state,
          builder: (context, _) => MaterialApp(
            title: 'AME Smart Fitness AI',
            debugShowCheckedModeBanner: false,
            locale: state.locale,
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: buildTheme(Brightness.light, state.textScale),
            darkTheme: buildTheme(Brightness.dark, state.textScale),
            themeMode: state.themeMode,
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(state.textScale)),
              child: child!,
            ),
            home: const Gate(),
          ),
        ),
      );
}

/// Routes to owner setup → login → onboarding → home.
class Gate extends StatelessWidget {
  const Gate({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return FutureBuilder<bool>(
      future: s.hasOwner(),
      builder: (c, snap) {
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        if (!snap.data!) return const OwnerSetupScreen();
        if (!s.loggedIn) return const LoginScreen();
        if (s.profile == null) return const OnboardingScreen();
        return const HomeScreen();
      },
    );
  }
}
