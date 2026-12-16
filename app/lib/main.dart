import 'package:flutter/material.dart';

import 'api.dart';
import 'notifications.dart';
import 'preferences.dart';
import 'refresh_bus.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'session.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([
    Notifications.init(),
    AppPreferences.load(),
  ]);
  final session = await Session.load();
  runApp(RecallApp(initial: session));
}

class RecallApp extends StatefulWidget {
  const RecallApp({super.key, this.initial});

  final Session? initial;

  @override
  State<RecallApp> createState() => _RecallAppState();
}

class _RecallAppState extends State<RecallApp> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _refreshBus = RecallRefreshBus();
  Api? _api;
  bool _handlingUnauthorized = false;

  @override
  void initState() {
    super.initState();
    final s = widget.initial;
    if (s != null) {
      _api = _buildApi(s.baseUrl, s.token);
      Notifications.sync(_api!);
    }
  }

  @override
  void dispose() {
    _refreshBus.dispose();
    super.dispose();
  }

  Api _buildApi(String baseUrl, String token) {
    return Api(
      baseUrl,
      token,
      onUnauthorized: _handleUnauthorized,
    );
  }

  Future<void> _handleUnauthorized() async {
    if (_handlingUnauthorized || _api == null) return;
    _handlingUnauthorized = true;
    await _onLogout();
    _messengerKey.currentState?.showSnackBar(
      const SnackBar(content: Text('Session expired — please log in again.')),
    );
    _handlingUnauthorized = false;
  }

  Future<void> _onLogin(String baseUrl, String token) async {
    await Session(baseUrl: baseUrl, token: token).save();
    if (!mounted) return;
    setState(() => _api = _buildApi(baseUrl, token));
    Notifications.sync(_api!);
  }

  Future<void> _onLogout() async {
    await Session.clear();
    await Notifications.cancelAll();
    if (!mounted) return;
    setState(() => _api = null);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppPreferences.themeMode,
      builder: (context, mode, _) {
        return MaterialApp(
          title: 'Recall',
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: _messengerKey,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: mode,
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            physics: const ClampingScrollPhysics(),
          ),
          home: _api == null
              ? LoginScreen(onLogin: _onLogin)
              : HomeScreen(
                  api: _api!,
                  refreshBus: _refreshBus,
                  onLogout: _onLogout,
                ),
        );
      },
    );
  }
}
