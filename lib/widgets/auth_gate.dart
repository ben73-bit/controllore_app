import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../screens/dashboard_screen.dart';
import '../screens/login_screen.dart';
import '../services/app_preferences.dart';
import '../services/realtime_sync_service.dart';
import '../services/supabase_service.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final supabaseService = SupabaseService();

    return StreamBuilder<AuthState>(
      stream: supabaseService.onAuthStateChange,
      builder: (context, snapshot) {
        // Se stiamo ancora in attesa della prima risposta da Supabase
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final session =
            snapshot.data?.session ?? supabaseService.currentSession;

        WidgetsBinding.instance.addPostFrameCallback((_) {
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
        });

        if (session != null) {
          return const DashboardScreen();
        }

        return const LoginScreen();
      },
    );
  }
}
