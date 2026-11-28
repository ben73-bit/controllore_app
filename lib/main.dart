import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'services/app_preferences.dart';
import 'theme/app_theme.dart';
import 'widgets/auth_gate.dart';

const String _supabaseUrl = 'https://vwytuyexzbxkrncllyec.supabase.co';
const String _supabasePublishableKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InZ3eXR1eWV4emJ4a3JuY2xseWVjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODIyMjkxMzksImV4cCI6MjA5NzgwNTEzOX0.YweByFnt2Xbh6CDWJ6I87aMQM3719sLxd9Z2TaUfbcg';

Future<String?> _initSupabase() async {
  try {
    await Supabase.initialize(
      url: _supabaseUrl,
      publishableKey: _supabasePublishableKey,
    );
    return null;
  } catch (e) {
    debugPrint('Errore inizializzazione Supabase: $e');
    return e.toString();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inizializza i dati di localizzazione per le date (it_IT)
  try {
    await initializeDateFormatting('it_IT', null);
  } catch (e) {
    debugPrint('Errore inizializzazione date formatting: $e');
  }

  // Initialize Supabase
  final initError = await _initSupabase();

  // Inizializza preferenze locali (tema e immagine profilo)
  final currentUserId = initError == null
      ? Supabase.instance.client.auth.currentUser?.id
      : null;
  await AppPreferences.instance.init(userId: currentUserId);

  runApp(ControllOreApp(initialSupabaseError: initError));
}

class ControllOreApp extends StatefulWidget {
  final String? initialSupabaseError;

  const ControllOreApp({super.key, this.initialSupabaseError});

  @override
  State<ControllOreApp> createState() => _ControllOreAppState();
}

class _ControllOreAppState extends State<ControllOreApp> {
  String? _supabaseError;
  bool _isRetrying = false;

  @override
  void initState() {
    super.initState();
    _supabaseError = widget.initialSupabaseError;
  }

  Future<void> _retryInit() async {
    setState(() => _isRetrying = true);
    final error = await _initSupabase();
    if (error == null) {
      await AppPreferences.instance.loadAvatarForUser(
        Supabase.instance.client.auth.currentUser?.id,
      );
    }
    if (mounted) {
      setState(() {
        _supabaseError = error;
        _isRetrying = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppPreferences.instance.themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'ControllOre',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          home: _supabaseError == null
              ? const AuthGate()
              : Scaffold(
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            size: 64,
                            color: Colors.red,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Impossibile avviare il servizio',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(_supabaseError!, textAlign: TextAlign.center),
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: _isRetrying ? null : _retryInit,
                            icon: _isRetrying
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.refresh),
                            label: Text(
                              _isRetrying ? 'Riprovo...' : 'Riprova',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
