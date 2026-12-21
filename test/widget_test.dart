import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:controllore_app/main.dart';
import 'package:controllore_app/models/contract.dart';
import 'package:controllore_app/models/lesson.dart';
import 'package:controllore_app/utils/ics_parser.dart';
import 'package:controllore_app/widgets/multi_date_picker_dialog.dart';
import 'package:controllore_app/widgets/user_avatar.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('it_IT', null);
  });
  group('IcsParser', () {
    test('parses basic VEVENT correctly', () {
      const icsContent = '''BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//ControllOre//IT
BEGIN:VEVENT
UID:test-123@example.com
DTSTART:20261025T090000Z
DTEND:20261025T110000Z
SUMMARY:Lezione di Matematica
STATUS:CONFIRMED
END:VEVENT
END:VCALENDAR''';

      final lessons = IcsParser.parse(icsContent);
      expect(lessons.length, 1);
      expect(lessons.first.id, 'test-123@example.com');
      expect(lessons.first.summary, 'Lezione di Matematica');
      expect(lessons.first.duration, '02:00');
    });

    test('skips cancelled events and handles folding, escaping, TZID and sorting', () {
      const icsContent = '''BEGIN:VCALENDAR
BEGIN:VEVENT
UID:cancelled-1
DTSTART:20261026T100000Z
DTEND:20261026T120000Z
SUMMARY:Annullata
STATUS:CANCELLED
END:VEVENT
BEGIN:VEVENT
UID:later-event
DTSTART;TZID=Europe/Rome:20261028T140000
DTEND;TZID=Europe/Rome:20261028T153000
SUMMARY:Corso Flutter\\, Dart e
  Architettura\\; modulo 2
END:VEVENT
BEGIN:VEVENT
UID:earlier-event
DTSTART;VALUE=DATE:20261020
DTEND;VALUE=DATE:20261020
SUMMARY:Seminario
END:VEVENT
END:VCALENDAR''';

      final lessons = IcsParser.parse(icsContent);
      expect(lessons.length, 2);
      expect(lessons[0].id, 'earlier-event');
      expect(lessons[0].duration, '01:00'); // guard when end <= start
      expect(lessons[1].id, 'later-event');
      expect(lessons[1].duration, '01:30');
      expect(lessons[1].summary, 'Corso Flutter, Dart e Architettura; modulo 2');
    });
  });

  group('Contract model', () {
    test('serializes and deserializes snake_case and PascalCase JSON', () {
      final fromDesktop = Contract.fromJson({
        'Company': 'Acme Srl',
        'ContractNumber': 'CNT-2026-01',
        'HourlyRate': 45.5,
        'TotalHours': 100,
        'BilledHours': 20,
        'StartDate': '2026-01-10T00:00:00.000Z',
        'EndDate': '2026-12-31T00:00:00.000Z',
      });

      expect(fromDesktop.companyName, 'Acme Srl');
      expect(fromDesktop.contractNumber, 'CNT-2026-01');
      expect(fromDesktop.displayName, 'Acme Srl (CNT-2026-01)');
      expect(fromDesktop.hourlyRate, 45.5);
      expect(fromDesktop.totalHoursLimit, 100.0);
      expect(fromDesktop.billedHours, 20.0);
      expect(fromDesktop.endDate, isNotNull);

      final withoutEnd = Contract(
        id: 'abc',
        companyName: 'Beta SpA',
        hourlyRate: 50,
        startDate: DateTime.utc(2026, 2, 1),
        endDate: null,
      );
      final json = withoutEnd.toJson();
      expect(json.containsKey('end_date'), isTrue);
      expect(json['end_date'], isNull);
      expect(withoutEnd.displayName, 'Beta SpA');
    });
  });

  group('Lesson model', () {
    test('serializes and deserializes fields including location and isPaid', () {
      final lesson = Lesson.fromJson({
        'id': 'les-1',
        'contract_id': 'cnt-1',
        'start_date_time': '2026-05-10T09:00:00.000Z',
        'duration': '02:30:00',
        'is_confirmed': true,
        'summary': 'Docenza Cloud',
        'description': 'Modulo Kubernetes',
        'location': 'Aula 3',
        'is_billed': true,
        'invoice_number': 'FAT-12',
        'invoice_date': '2026-05-31T00:00:00.000Z',
        'amount': 125.0,
        'is_paid': true,
      });

      expect(lesson.id, 'les-1');
      expect(lesson.location, 'Aula 3');
      expect(lesson.isPaid, isTrue);

      final json = lesson.toJson();
      expect(json['id'], 'les-1');
      expect(json['location'], 'Aula 3');
      expect(json['is_paid'], isTrue);

      final newLesson = Lesson(
        id: '',
        contractId: null,
        startDateTime: DateTime.utc(2026, 6, 1, 10, 0),
        duration: '01:00:00',
        amount: null,
      );
      final newJson = newLesson.toJson();
      expect(newJson.containsKey('id'), isFalse);
      expect(newJson.containsKey('contract_id'), isTrue);
      expect(newJson['contract_id'], isNull);
      expect(newJson.containsKey('amount'), isTrue);
      expect(newJson['amount'], isNull);
    });
  });

  group('Widget smoke tests', () {
    testWidgets('ControllOreApp renders fallback screen on Supabase init error',
        (tester) async {
      await tester.pumpWidget(
        const ControllOreApp(initialSupabaseError: 'Connessione assente'),
      );
      await tester.pump();

      expect(find.text('Impossibile avviare il servizio'), findsOneWidget);
      expect(find.text('Connessione assente'), findsOneWidget);
      expect(find.text('Riprova'), findsOneWidget);
    });

    testWidgets('UserAvatar renders default person icon when no avatar is set',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: UserAvatar())),
        ),
      );

      expect(find.byIcon(Icons.person), findsOneWidget);
    });

    testWidgets('MultiDatePickerDialog selects multiple days and returns sorted list',
        (tester) async {
      List<DateTime>? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showDialog<List<DateTime>>(
                    context: context,
                    builder: (_) => MultiDatePickerDialog(
                      initialDates: [DateTime(2026, 12, 10)],
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                    ),
                  );
                },
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Apri'));
      await tester.pumpAndSettle();

      expect(find.text('1 giorno selezionato'), findsOneWidget);

      // Aggiunge il 15 e il 5 dicembre (fuori ordine) per verificare ordinamento
      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5'));
      await tester.pumpAndSettle();

      expect(find.text('3 giorni selezionati'), findsOneWidget);
      expect(find.text('Conferma (3)'), findsOneWidget);

      await tester.tap(find.text('Conferma (3)'));
      await tester.pumpAndSettle();

      expect(result, [
        DateTime(2026, 12, 5),
        DateTime(2026, 12, 10),
        DateTime(2026, 12, 15),
      ]);
    });
  });
}
