import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Servizio singleton che mantiene attiva una singola sottoscrizione
/// Supabase Realtime (Postgres Changes) per l'utente autenticato,
/// allineando automaticamente in tempo reale app mobile e versione Web.
class RealtimeSyncService {
  RealtimeSyncService._();

  static final RealtimeSyncService instance = RealtimeSyncService._();

  static const Duration _debounceDuration = Duration(milliseconds: 250);
  static const Duration _retryDelay = Duration(seconds: 3);

  final StreamController<void> _contractsController =
      StreamController<void>.broadcast();
  final StreamController<void> _lessonsController =
      StreamController<void>.broadcast();
  final StreamController<void> _anyChangeController =
      StreamController<void>.broadcast();

  RealtimeChannel? _channel;
  String? _activeUserId;
  String? _lastAccessToken;
  bool _isSubscribed = false;
  bool _hasSubscribedOnce = false;
  Timer? _debounceTimer;
  Timer? _retryTimer;
  bool _pendingContracts = false;
  bool _pendingLessons = false;

  /// Emesso quando la tabella `contracts` cambia su qualsiasi dispositivo.
  Stream<void> get onContractsChanged => _contractsController.stream;

  /// Emesso quando la tabella `lessons` cambia su qualsiasi dispositivo.
  Stream<void> get onLessonsChanged => _lessonsController.stream;

  /// Emesso quando cambia `contracts` oppure `lessons` su qualsiasi dispositivo.
  Stream<void> get onAnyDataChanged => _anyChangeController.stream;

  /// Avvia o aggiorna la sottoscrizione Realtime per [userId].
  /// Gestisce automaticamente il refresh del JWT e il ripristino su errore.
  void startForUser(String userId, {String? accessToken}) {
    if (userId.isEmpty) return;

    final client = Supabase.instance.client;
    final token = accessToken ?? client.auth.currentSession?.accessToken;
    final tokenChanged = token != null && token != _lastAccessToken;

    if (token != null && token.isNotEmpty) {
      client.realtime.setAuth(token);
      _lastAccessToken = token;
    }

    if (_activeUserId == userId && _channel != null) {
      if (_isSubscribed) {
        return;
      }
      // Se il canale precedente aveva fallito (es. JWT scaduto all'avvio a freddo)
      // ed è arrivato un token nuovo, riconnette subito.
      if (!tokenChanged) {
        return;
      }
    }

    _teardownChannel();
    _activeUserId = userId;
    _subscribe(userId);
  }

  /// Interrompe e rimuove il canale Realtime attivo (es. al logout).
  void stop() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _pendingContracts = false;
    _pendingLessons = false;
    _activeUserId = null;
    _lastAccessToken = null;
    _hasSubscribedOnce = false;
    _teardownChannel();
  }

  void _teardownChannel() {
    _isSubscribed = false;
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      unawaited(Supabase.instance.client.removeChannel(channel));
    }
  }

  void _subscribe(String userId) {
    _retryTimer?.cancel();
    _retryTimer = null;

    final client = Supabase.instance.client;
    final session = client.auth.currentSession;
    if (session != null && session.accessToken.isNotEmpty) {
      client.realtime.setAuth(session.accessToken);
      _lastAccessToken = session.accessToken;
    }

    final channelName =
        'controllore_sync_${userId}_${DateTime.now().millisecondsSinceEpoch}';

    _channel = client
        .channel(channelName)
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'contracts',
          callback: (payload) => _handlePayload(payload, isContract: true),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'lessons',
          callback: (payload) => _handlePayload(payload, isContract: false),
        )
        .subscribe((status, [error]) {
          if (_activeUserId != userId) return;

          if (status == RealtimeSubscribeStatus.subscribed) {
            _isSubscribed = true;
            if (_hasSubscribedOnce) {
              // Riconnessione dopo sospensione/token refresh: riallinea tutte le viste.
              _scheduleNotify(contracts: true, lessons: true);
            }
            _hasSubscribedOnce = true;
            debugPrint('RealtimeSyncService sottoscritto ($channelName)');
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut ||
              status == RealtimeSubscribeStatus.closed) {
            _isSubscribed = false;
            if (error != null) {
              debugPrint('RealtimeSyncService errore canale: $error');
            }
            _scheduleRetry(userId);
          }
        });
  }

  void _scheduleRetry(String userId) {
    if (_activeUserId != userId) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryDelay, () {
      if (_activeUserId != userId || _isSubscribed) return;
      _teardownChannel();
      _subscribe(userId);
    });
  }

  void _handlePayload(
    PostgresChangePayload payload, {
    required bool isContract,
  }) {
    final activeUid = _activeUserId;
    if (activeUid == null) return;

    final newUserId = payload.newRecord['user_id']?.toString();
    final oldUserId = payload.oldRecord['user_id']?.toString();
    final eventUserId = newUserId ?? oldUserId;

    // Ignora eventuali eventi di altri utenti (es. DELETE ricevuti prima del filtro).
    if (eventUserId != null &&
        eventUserId.isNotEmpty &&
        eventUserId != activeUid) {
      return;
    }

    _scheduleNotify(contracts: isContract, lessons: !isContract);
  }

  void _scheduleNotify({required bool contracts, required bool lessons}) {
    _pendingContracts = _pendingContracts || contracts;
    _pendingLessons = _pendingLessons || lessons;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounceDuration, () {
      final notifyContracts = _pendingContracts;
      final notifyLessons = _pendingLessons;
      _pendingContracts = false;
      _pendingLessons = false;

      if (notifyContracts && !_contractsController.isClosed) {
        _contractsController.add(null);
      }
      if (notifyLessons && !_lessonsController.isClosed) {
        _lessonsController.add(null);
      }
      if ((notifyContracts || notifyLessons) && !_anyChangeController.isClosed) {
        _anyChangeController.add(null);
      }
    });
  }
}
