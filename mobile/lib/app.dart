import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data/shelves_api.dart';
import 'state/cart.dart';
import 'state/session.dart';
import 'ui/screens/auth_screens.dart';
import 'ui/screens/manager_screens.dart';
import 'ui/screens/worker_screens.dart';
import 'ui/strings.dart';
import 'ui/widgets/common.dart';

final GlobalKey<NavigatorState> rootNavigator = GlobalKey<NavigatorState>();

class ShelvesApp extends StatefulWidget {
  const ShelvesApp({super.key, required this.session, required this.cart});

  final SessionController session;
  final CartController cart;

  @override
  State<ShelvesApp> createState() => _ShelvesAppState();
}

class _ShelvesAppState extends State<ShelvesApp> {
  @override
  void initState() {
    super.initState();
    widget.session.onSignedOut(() {
      widget.cart.clear();
      rootNavigator.currentState?.popUntil((r) => r.isFirst);
    });
    widget.session.restore();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: widget.session),
          ChangeNotifierProvider.value(value: widget.cart),
          Provider<ShelvesApi>.value(value: widget.session.api),
        ],
        child: MaterialApp(
          navigatorKey: rootNavigator,
          title: S.appName,
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F5D62)),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(minimumSize: const Size(kTouch, kTouch)),
            ),
          ),
          home: const SessionGate(),
        ),
      );
}

/// Splash / session gate: restores the session and routes by role (FR-X02).
class SessionGate extends StatelessWidget {
  const SessionGate({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    switch (session.status) {
      case SessionStatus.restoring:
        return const Scaffold(body: LoadingView());
      case SessionStatus.restoreFailed:
        return Scaffold(
          body: SafeArea(
            child: MessageView(
              message: S.restoreFailed,
              icon: Icons.cloud_off,
              onRetry: session.restore,
            ),
          ),
        );
      case SessionStatus.signedOut:
        return const LoginScreen();
      case SessionStatus.signedIn:
        final user = session.user!;
        if (user.mustChangePassword) {
          return ChangePasswordScreen(key: ValueKey('cp-${user.id}'), forced: true);
        }
        return user.isManager
            ? ManagerDashboard(key: ValueKey(user.id))
            : WorkerHome(key: ValueKey(user.id));
    }
  }
}
