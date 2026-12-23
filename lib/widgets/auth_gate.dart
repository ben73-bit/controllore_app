import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../screens/dashboard_screen.dart';
import '../screens/login_screen.dart';
import '../screens/reset_password_screen.dart';
import '../services/app_preferences.dart';
import '../services/realtime_sync_service.dart';
import '../services/supabase_service.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final SupabaseService _supabaseService = SupabaseService();
  StreamSubscription<AuthState>? _authSub;

  Session? _session;
  bool _isInitializing = true;
  bool _isPasswordRecovery = false;

  @override
  void initState() {
    super.initState();
    _session = _supabaseService.currentSession;
    _syncServicesForSession(_session);

    _authSub = _supabaseService.onAuthStateChange.listen((authState) {
      if (!mounted) return;
      final session = authState.session ?? _supabaseService.currentSession;
      final isRecovery = authState.event == AuthChangeEvent.passwordRecovery;
      final isSignedOut = authState.event == AuthChangeEvent.signedOut;

      setState(() {
        _isInitializing = false;
        _session = session;
        if (isRecovery) {
          _isPasswordRecovery = true;
        } else if (isSignedOut) {
          _isPasswordRecovery = false;
        }
      });

      _syncServicesForSession(session);
    });

    // Se abbiamo già una sessione locale o nessun evento pendente, non blocca sullo spinner
    Future.microtask(() {
      if (mounted && _isInitializing) {
        setState(() => _isInitializing = false);
      }
    });
  }

  void _syncServicesForSession(Session? session) {
    final uid = session?.user.id;
    AppPreferences.instance.loadAvatarForUser(uid);
    if (uid != null) {
      RealtimeSyncService.instance.startForUser(
        uid,
        accessToken: session?.accessToken,
      );
    } else {
      RealtimeSyncService.instance.stop();
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isInitializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_isPasswordRecovery && _session != null) {
      return ResetPasswordScreen(
        onCompleted: () {
          if (mounted) {
            setState(() => _isPasswordRecovery = false);
          }
        },
      );
    }

    if (_session != null) {
      return const DashboardScreen();
    }

    return const LoginScreen();
  }
}
