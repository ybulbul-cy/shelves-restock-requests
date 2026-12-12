import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/config.dart';
import 'core/token_store.dart';
import 'data/shelves_api.dart';
import 'state/cart.dart';
import 'state/session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final AppConfig config;
  try {
    config = AppConfig.fromEnvironment();
  } on ConfigError catch (e) {
    runApp(ConfigErrorApp(message: e.message));
    return;
  }
  final tokens = SecureTokenStore();
  final api = ShelvesApi(ApiClient(baseUrl: config.baseUrl, tokens: tokens));
  runApp(ShelvesApp(
    session: SessionController(api: api, tokens: tokens),
    cart: CartController(api),
  ));
}

/// Shown when the build was made without a valid API_BASE_URL.
class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('إعداد التطبيق غير مكتمل: $message', textAlign: TextAlign.center),
              ),
            ),
          ),
        ),
      );
}
