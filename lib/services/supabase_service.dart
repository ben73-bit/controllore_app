import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../models/contract.dart';
import '../models/lesson.dart';

class SupabaseService {
  final SupabaseClient _client = Supabase.instance.client;
  static const Duration _timeout = Duration(seconds: 10);

  // --- Auth ---

  User? get currentUser => _client.auth.currentUser;
  Session? get currentSession => _client.auth.currentSession;
  Stream<AuthState> get onAuthStateChange => _client.auth.onAuthStateChange;

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    return await _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) async {
    return await _client.auth.signUp(email: email, password: password);
  }

  static const String mobileResetRedirectUrl =
      'it.simonebenzi.controllore://reset-callback';
  static const String webResetRedirectUrl = 'https://controllore-app.web.app';

  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  /// Invia l'email di recupero password con redirect appropriato per Web o Android.
  Future<void> resetPasswordForEmail(String email) async {
    final redirectTo = kIsWeb
        ? (Uri.base.origin.startsWith('http')
              ? Uri.base.origin
              : webResetRedirectUrl)
        : mobileResetRedirectUrl;

    await _client.auth.resetPasswordForEmail(email, redirectTo: redirectTo);
  }

  /// Aggiorna la password dell'utente corrente (usato nel flusso di recupero password).
  Future<UserResponse> updatePassword(String newPassword) async {
    return await _client.auth.updateUser(UserAttributes(password: newPassword));
  }

  // --- Contratti ---

  Future<List<Contract>> getContracts() async {
    try {
      final response = await _client
          .from('contracts')
          .select('*, lessons(duration, is_billed)')
          .order('start_date', ascending: false);

      return (response as List).map((json) {
        final map = Map<String, dynamic>.from(json as Map);

        if (map['lessons'] is List) {
          final lessonsList = map['lessons'] as List;
          double calculatedBilledHours = 0.0;
          for (final l in lessonsList) {
            if (l is Map && (l['is_billed'] == true)) {
              final durationStr = l['duration'] as String?;
              if (durationStr != null && durationStr.isNotEmpty) {
                final parts = durationStr.split(':');
                if (parts.length >= 2) {
                  final hours = int.tryParse(parts[0]) ?? 0;
                  final minutes = int.tryParse(parts[1]) ?? 0;
                  calculatedBilledHours += hours + (minutes / 60.0);
                }
              }
            }
          }
          map['billed_hours'] = calculatedBilledHours;
        }

        return Contract.fromJson(map);
      }).toList();
    } catch (_) {
      final response = await _client
          .from('contracts')
          .select()
          .order('start_date', ascending: false);
      return (response as List).map((json) => Contract.fromJson(json)).toList();
    }
  }

  Future<Contract> insertContract(Contract contract) async {
    final uid = _client.auth.currentUser?.id;
    final json = contract.toJson();
    if (uid != null) json['user_id'] = uid;
    final response = await _client
        .from('contracts')
        .insert(json)
        .select()
        .single();
    return Contract.fromJson(response);
  }

  Future<void> updateContract(Contract contract) async {
    await _client
        .from('contracts')
        .update(contract.toJson())
        .eq('id', contract.id!);
  }

  Future<void> deleteContract(String contractId) async {
    await _client.from('contracts').delete().eq('id', contractId);
  }

  // --- Lezioni ---

  Future<List<Lesson>> getRecentLessons({int limit = 5}) async {
    final response = await _client
        .from('lessons')
        .select()
        .order('start_date_time', ascending: false)
        .limit(limit)
        .timeout(_timeout);
    return (response as List).map((json) => Lesson.fromJson(json)).toList();
  }

  Future<List<Lesson>> getLessonsForContract(String contractId) async {
    final response = await _client
        .from('lessons')
        .select()
        .eq('contract_id', contractId)
        .order('start_date_time', ascending: false);
    return (response as List).map((json) => Lesson.fromJson(json)).toList();
  }

  static const String _nullableContractErrorMessage =
      'Il database richiede ancora un contratto obbligatorio su "lessons.contract_id".\n\n'
      'Esegui questo comando nell\'Editor SQL di Supabase:\n'
      'ALTER TABLE public.lessons ALTER COLUMN contract_id DROP NOT NULL;';

  Future<Lesson> insertLesson(Lesson lesson) async {
    final uid = _client.auth.currentUser?.id;
    final json = lesson.toJson();
    if (uid != null) json['user_id'] = uid;
    try {
      final response = await _client
          .from('lessons')
          .insert(json)
          .select()
          .single();
      return Lesson.fromJson(response);
    } on PostgrestException catch (e) {
      if (e.code == '23502' && e.message.contains('contract_id')) {
        throw _nullableContractErrorMessage;
      }
      rethrow;
    }
  }

  Future<void> updateLesson(Lesson lesson) async {
    try {
      await _client.from('lessons').update(lesson.toJson()).eq('id', lesson.id);
    } on PostgrestException catch (e) {
      if (e.code == '23502' && e.message.contains('contract_id')) {
        throw _nullableContractErrorMessage;
      }
      rethrow;
    }
  }

  /// Recupera i valori unici non vuoti del campo [summary] per l'utente corrente.
  Future<List<String>> getUniqueSummaries() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return [];

    try {
      final response = await _client
          .from('lessons')
          .select('summary')
          .eq('user_id', uid)
          .timeout(_timeout);

      final list = response as List;
      final Set<String> unique = {};
      for (final item in list) {
        if (item is Map && item['summary'] != null) {
          final s = item['summary'].toString().trim();
          if (s.isNotEmpty) {
            unique.add(s);
          }
        }
      }
      final result = unique.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return result;
    } catch (_) {
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Helpers privati

  /// Converte una stringa "HH:mm:ss" o "HH:mm" in un oggetto [Duration].
  Duration _parseDuration(String s) {
    final parts = s.split(':');
    final h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
    final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    final sec = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
    return Duration(hours: h, minutes: m, seconds: sec);
  }

  // ---------------------------------------------------------------------------

  DateTime _asWallClockUtc(DateTime dt) => DateTime.utc(
    dt.year,
    dt.month,
    dt.day,
    dt.hour,
    dt.minute,
    dt.second,
    dt.millisecond,
    dt.microsecond,
  );

  /// Verifica se esiste una sovrapposizione oraria con lezioni già pianificate.
  ///
  /// Due intervalli [A_start, A_end) e [B_start, B_end) si sovrappongono se:
  ///   A_start < B_end  AND  B_start < A_end
  Future<bool> checkOverlap({
    required DateTime start,
    required String duration,
    String? excludeId,
  }) async {
    final conflicts = await findOverlappingDates(
      starts: [start],
      duration: duration,
      excludeId: excludeId,
    );
    return conflicts.isNotEmpty;
  }

  /// Verifica in un'unica query quali tra le date/orari di [starts]
  /// si sovrappongono con lezioni già pianificate per l'utente corrente.
  Future<List<DateTime>> findOverlappingDates({
    required List<DateTime> starts,
    required String duration,
    String? excludeId,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null || starts.isEmpty) return [];

    final parsedDuration = _parseDuration(duration);
    final normalizedStarts = starts.map(_asWallClockUtc).toList();
    final maxEndUtc = normalizedStarts
        .map((s) => s.add(parsedDuration))
        .reduce((a, b) => a.isAfter(b) ? a : b);

    var query = _client
        .from('lessons')
        .select('id, start_date_time, duration')
        .eq('user_id', uid)
        .lt('start_date_time', maxEndUtc.toIso8601String());

    if (excludeId != null && excludeId.isNotEmpty) {
      query = query.neq('id', excludeId);
    }

    final response = await query;
    final list = response as List;

    final existingRanges = <(DateTime, DateTime)>[];
    for (final item in list) {
      final rawStart = item['start_date_time'] as String?;
      if (rawStart == null) continue;
      final existingStart = DateTime.parse(rawStart).toUtc();
      final existingEnd = existingStart.add(
        _parseDuration((item['duration'] ?? '00:00:00').toString()),
      );
      existingRanges.add((existingStart, existingEnd));
    }

    final conflicts = <DateTime>[];
    for (int i = 0; i < starts.length; i++) {
      final newStartUtc = normalizedStarts[i];
      final newEndUtc = newStartUtc.add(parsedDuration);
      final hasConflict = existingRanges.any(
        (range) => range.$1.isBefore(newEndUtc) && range.$2.isAfter(newStartUtc),
      );
      if (hasConflict) {
        conflicts.add(starts[i]);
      }
    }

    return conflicts;
  }

  /// Inserisce più lezioni create manualmente in un'unica chiamata batch,
  /// mantenendo lo stesso formato data/ora di [insertLesson].
  Future<void> insertLessonsBatch(List<Lesson> lessons) async {
    if (lessons.isEmpty) return;

    final uid = _client.auth.currentUser?.id;
    const uuid = Uuid();
    final items = lessons.map((l) {
      final json = l.toJson();
      if (l.id.isEmpty) {
        json['id'] = uuid.v4();
      }
      if (uid != null) json['user_id'] = uid;
      return json;
    }).toList();

    try {
      await _client.from('lessons').insert(items);
    } on PostgrestException catch (e) {
      if (e.code == '23502' && e.message.contains('contract_id')) {
        throw _nullableContractErrorMessage;
      }
      rethrow;
    }
  }

  /// Inserisce una lista di lezioni in blocco.
  Future<void> insertLessons(List<Lesson> lessons) async {
    if (lessons.isEmpty) return;

    final uid = _client.auth.currentUser?.id;
    final uuid = const Uuid();
    final items = lessons.map((l) {
      final map = <String, dynamic>{
        'id': uuid.v4(),
        'start_date_time': l.startDateTime.toUtc().toIso8601String(),
        'duration': l.duration,
        'is_confirmed': l.isConfirmed,
        'is_billed': l.isBilled,
      };
      if (uid != null) map['user_id'] = uid;
      if (l.contractId != null && l.contractId!.isNotEmpty) {
        map['contract_id'] = l.contractId;
      }
      if (l.summary != null) map['summary'] = l.summary;
      if (l.description != null) map['description'] = l.description;
      if (l.location != null) map['location'] = l.location;
      if (l.invoiceNumber != null) map['invoice_number'] = l.invoiceNumber;
      if (l.invoiceDate != null) {
        map['invoice_date'] = l.invoiceDate!.toUtc().toIso8601String();
      }
      if (l.amount != null) map['amount'] = l.amount;
      return map;
    }).toList();

    try {
      await _client.from('lessons').insert(items);
    } on PostgrestException catch (e) {
      if (e.code == '23502' && e.message.contains('contract_id')) {
        throw _nullableContractErrorMessage;
      }
      rethrow;
    }
  }

  Future<void> deleteLesson(String lessonId) async {
    await _client.from('lessons').delete().eq('id', lessonId);
  }

  /// Elimina una lista di lezioni in blocco (Batch Delete).
  Future<void> deleteLessonsBatch(List<String> lessonIds) async {
    if (lessonIds.isEmpty) return;
    await _client.from('lessons').delete().inFilter('id', lessonIds);
  }

  /// Assegna un contratto ad una lista di lezioni ricalcolando l'importo.
  /// Esegue un'unica chiamata al database (Batch Update tramite Upsert).
  Future<void> assignContractToLessons({
    required List<Lesson> lessons,
    required Contract contract,
  }) async {
    if (lessons.isEmpty) return;

    final uid = _client.auth.currentUser?.id;
    final updates = lessons.map((l) {
      double? amount;
      final parts = l.duration.split(':');
      if (parts.length >= 2) {
        final hours =
            (int.tryParse(parts[0]) ?? 0) +
            (int.tryParse(parts[1]) ?? 0) / 60.0;
        amount = hours * contract.hourlyRate;
      }

      // Creiamo il JSON aggiornato partendo dalla lezione esistente
      final json = l.toJson();
      json['contract_id'] = contract.id;
      json['amount'] = amount;
      if (uid != null) json['user_id'] = uid;

      // Assicuriamoci che le date siano in formato stringa ISO per PostgreSQL
      json['start_date_time'] = l.startDateTime.toUtc().toIso8601String();
      if (l.invoiceDate != null) {
        json['invoice_date'] = l.invoiceDate!.toUtc().toIso8601String();
      }

      return json;
    }).toList();

    // Upsert aggiorna i record se l'ID è già presente
    await _client.from('lessons').upsert(updates);
  }

  /// Segna le lezioni selezionate come fatturate (Batch Update).
  Future<void> markLessonsAsBilled({
    required List<String> lessonIds,
    required String invoiceNumber,
    required DateTime invoiceDate,
  }) async {
    if (lessonIds.isEmpty) return;
    await _client
        .from('lessons')
        .update({
          'is_billed': true,
          'invoice_number': invoiceNumber,
          'invoice_date': invoiceDate.toIso8601String(),
        })
        .inFilter('id', lessonIds);
  }

  Future<void> unmarkLessonBilling(String lessonId) async {
    await _client
        .from('lessons')
        .update({
          'is_billed': false,
          'invoice_number': null,
          'invoice_date': null,
        })
        .eq('id', lessonId);

    try {
      await _client
          .from('lessons')
          .update({'is_paid': false})
          .eq('id', lessonId);
    } catch (_) {
      // Ignora se la colonna is_paid non è ancora stata creata nel DB
    }
  }

  /// Aggiorna lo stato di pagamento (Pagata / Non Pagata) per una fattura o lista di lezioni.
  Future<void> markInvoicePaymentStatus({
    required List<String> lessonIds,
    required bool isPaid,
  }) async {
    if (lessonIds.isEmpty) return;

    try {
      await _client
          .from('lessons')
          .update({'is_paid': isPaid})
          .inFilter('id', lessonIds);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST204' || e.message.contains('is_paid')) {
        throw 'La colonna "is_paid" non esiste ancora nella tabella "lessons" di Supabase.\n\nEsegui questo comando nell\'Editor SQL di Supabase:\nALTER TABLE lessons ADD COLUMN IF NOT EXISTS is_paid BOOLEAN DEFAULT FALSE;';
      }
      rethrow;
    }
  }

  Future<List<Lesson>> getUnbilledLessons() async {
    final response = await _client
        .from('lessons')
        .select()
        .eq('is_billed', false)
        .order('start_date_time', ascending: false);
    return (response as List).map((json) => Lesson.fromJson(json)).toList();
  }

  Future<List<Lesson>> getBilledLessons() async {
    final response = await _client
        .from('lessons')
        .select()
        .eq('is_billed', true)
        .order('invoice_date', ascending: false)
        .order('start_date_time', ascending: false);
    return (response as List).map((json) => Lesson.fromJson(json)).toList();
  }

  Future<List<Lesson>> getLessonsFiltered({
    String? contractId,
    DateTime? from,
    DateTime? to,
  }) async {
    var query = _client.from('lessons').select();

    if (contractId != null) {
      query = query.eq('contract_id', contractId);
    }
    if (from != null) {
      query = query.gte('start_date_time', from.toIso8601String());
    }
    if (to != null) {
      query = query.lt('start_date_time', to.toIso8601String());
    }

    final response = await query.order('start_date_time', ascending: false);
    return (response as List).map((json) => Lesson.fromJson(json)).toList();
  }

  // --- Calcoli Statistici ---

  Future<Map<String, dynamic>> getDashboardStats() async {
    final lessons = await _client
        .from('lessons')
        .select('duration, amount')
        .timeout(_timeout);
    return _aggregateLessons(lessons);
  }

  Future<Map<String, dynamic>> getDashboardStatsByMonth(
    int year,
    int month,
  ) async {
    final start = DateTime(year, month, 1).toIso8601String();
    final end = DateTime(year, month + 1, 1).toIso8601String();
    final lessons = await _client
        .from('lessons')
        .select('duration, amount')
        .gte('start_date_time', start)
        .lt('start_date_time', end)
        .timeout(_timeout);
    return _aggregateLessons(lessons);
  }

  Map<String, dynamic> _aggregateLessons(List<dynamic> lessons) {
    double totalHours = 0.0;
    double totalAmount = 0.0;
    for (var l in lessons) {
      final durationStr = l['duration'] as String?;
      if (durationStr != null && durationStr.isNotEmpty) {
        final parts = durationStr.split(':');
        if (parts.length >= 2) {
          final hours = int.tryParse(parts[0]) ?? 0;
          final minutes = int.tryParse(parts[1]) ?? 0;
          totalHours += hours + (minutes / 60.0);
        }
      }
      totalAmount += (l['amount'] as num?)?.toDouble() ?? 0.0;
    }
    return {'total_hours': totalHours, 'total_amount': totalAmount};
  }
}
