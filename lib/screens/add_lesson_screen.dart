import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../models/contract.dart';
import '../models/lesson.dart';
import '../services/supabase_service.dart';
import '../widgets/multi_date_picker_dialog.dart';
import '../widgets/responsive_layout.dart';

class AddLessonScreen extends StatefulWidget {
  /// Se [lesson] è fornito, la schermata è in modalità MODIFICA.
  final Lesson? lesson;

  const AddLessonScreen({super.key, this.lesson});

  @override
  State<AddLessonScreen> createState() => _AddLessonScreenState();
}

class _AddLessonScreenState extends State<AddLessonScreen> {
  final _formKey = GlobalKey<FormState>();
  final _summaryController = TextEditingController();
  final _descriptionController = TextEditingController();

  // Durata in ore e minuti separati per semplicità
  final _hoursController = TextEditingController(text: '1');
  final _minutesController = TextEditingController(text: '0');

  DateTime _startDate = DateTime.now();
  late List<DateTime> _selectedDates;
  TimeOfDay _startTime = TimeOfDay.now();
  Contract? _selectedContract;

  bool _isLoadingData = true;
  bool _isSaving = false;
  List<Contract> _contracts = [];
  List<String> _uniqueSummaries = [];
  TextEditingController? _activeSummaryController;
  String? _lastError; // mostrato permanentemente a schermo

  final SupabaseService _supabaseService = SupabaseService();

  bool get _isEditing => widget.lesson != null;

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    _selectedDates = [_dateOnly(DateTime.now())];
    _loadContracts();
    _loadUniqueSummaries();

    // Pre-popola i campi in modalità modifica
    if (_isEditing) {
      final l = widget.lesson!;
      _summaryController.text = l.summary ?? '';

      // Parsing della durata (formato HH:MM:SS o HH:MM)
      final parts = l.duration.split(':');
      if (parts.isNotEmpty) {
        _hoursController.text = (int.tryParse(parts[0]) ?? 1).toString();
      }
      if (parts.length > 1) {
        _minutesController.text = (int.tryParse(parts[1]) ?? 0).toString();
      }

      _startDate = l.startDateTime;
      _startTime = TimeOfDay(
        hour: l.startDateTime.hour,
        minute: l.startDateTime.minute,
      );
    }
  }

  @override
  void dispose() {
    _summaryController.dispose();
    _descriptionController.dispose();
    _hoursController.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  Future<void> _loadContracts() async {
    try {
      final contracts = await _supabaseService.getContracts();
      if (!mounted) return;
      setState(() {
        _contracts = contracts;
        if (_isEditing && widget.lesson!.contractId != null) {
          // Seleziona il contratto associato alla lezione da modificare, se presente
          final matches = _contracts.where(
            (c) => c.id == widget.lesson!.contractId,
          );
          _selectedContract = matches.isNotEmpty ? matches.first : null;
        } else {
          _selectedContract = null;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _lastError = 'Errore caricamento contratti: $e');
      }
    } finally {
      if (mounted) setState(() => _isLoadingData = false);
    }
  }

  Future<void> _loadUniqueSummaries() async {
    try {
      final summaries = await _supabaseService.getUniqueSummaries();
      if (mounted) {
        setState(() => _uniqueSummaries = summaries);
      }
    } catch (_) {
      // Ignora silenziosamente, non blocca l'operatività della schermata
    }
  }

  Future<void> _selectDate() async {
    if (_isEditing) {
      final picked = await showDatePicker(
        context: context,
        initialDate: _startDate,
        firstDate: DateTime(2000),
        lastDate: DateTime(2101),
      );
      if (picked != null) {
        setState(() => _startDate = picked);
      }
      return;
    }

    final pickedDates = await showDialog<List<DateTime>>(
      context: context,
      builder: (_) => MultiDatePickerDialog(
        initialDates: _selectedDates,
        firstDate: DateTime(2000),
        lastDate: DateTime(2101),
      ),
    );
    if (pickedDates != null && pickedDates.isNotEmpty) {
      setState(() {
        _selectedDates = pickedDates;
        _startDate = pickedDates.first;
      });
    }
  }

  Future<void> _selectTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked != null) {
      setState(() => _startTime = picked);
    }
  }

  Future<void> _saveLesson() async {
    FocusScope.of(context).unfocus();
    setState(() => _lastError = null); // Reset errore precedente

    if (!_formKey.currentState!.validate()) return;

    final h = int.tryParse(_hoursController.text) ?? 0;
    final m = int.tryParse(_minutesController.text) ?? 0;
    if (h == 0 && m == 0) {
      setState(
        () => _lastError = 'Inserisci una durata valida (almeno 1 minuto).',
      );
      return;
    }

    if (!_isEditing && _selectedDates.isEmpty) {
      setState(() => _lastError = 'Seleziona almeno un giorno.');
      return;
    }

    setState(() => _isSaving = true);

    try {
      final durationStr =
          '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:00';

      final targetDates = _isEditing ? [_startDate] : _selectedDates;
      final startDateTimes = targetDates
          .map(
            (d) => DateTime(
              d.year,
              d.month,
              d.day,
              _startTime.hour,
              _startTime.minute,
            ),
          )
          .toList();

      // ── Controllo sovrapposizione oraria su tutte le date selezionate ────
      final conflictingDates = await _supabaseService.findOverlappingDates(
        starts: startDateTimes,
        duration: durationStr,
        excludeId: _isEditing ? widget.lesson!.id : null,
      );
      if (conflictingDates.isNotEmpty) {
        if (!mounted) return;
        setState(() => _isSaving = false);
        final dateFmt = DateFormat('dd/MM/yyyy', 'it_IT');
        final conflictMessage = conflictingDates.length == 1
            ? 'Attenzione: esiste già una lezione pianificata in questo '
                  'intervallo orario (${dateFmt.format(conflictingDates.first)}). '
                  'Controlla gli orari.'
            : 'Attenzione: esistono già lezioni pianificate in questo '
                  'intervallo orario nei seguenti giorni:\n\n'
                  '${conflictingDates.map((d) => '• ${dateFmt.format(d)}').join('\n')}\n\n'
                  'Controlla gli orari o rimuovi i giorni in conflitto.';
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(
              Icons.warning_amber_rounded,
              color: Colors.orange,
              size: 40,
            ),
            title: const Text('Sovrapposizione Oraria'),
            content: Text(conflictMessage),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        return;
      }
      // ─────────────────────────────────────────────────────────────────────

      final totalHoursDecimal = h + (m / 60.0);
      final calculatedAmount = _selectedContract != null
          ? totalHoursDecimal * _selectedContract!.hourlyRate
          : null;

      final summaryText =
          (_activeSummaryController?.text ?? _summaryController.text).trim();

      if (_isEditing) {
        final lesson = Lesson(
          id: widget.lesson!.id,
          contractId: _selectedContract?.id,
          startDateTime: startDateTimes.first,
          duration: durationStr,
          isConfirmed: widget.lesson!.isConfirmed,
          summary: summaryText.isNotEmpty ? summaryText : null,
          description: _descriptionController.text.isNotEmpty
              ? _descriptionController.text.trim()
              : widget.lesson!.description,
          location: widget.lesson!.location,
          amount: calculatedAmount,
          isBilled: widget.lesson!.isBilled,
          invoiceNumber: widget.lesson!.invoiceNumber,
          invoiceDate: widget.lesson!.invoiceDate,
          isPaid: widget.lesson!.isPaid,
        );
        await _supabaseService.updateLesson(lesson);
      } else if (startDateTimes.length == 1) {
        final lesson = Lesson(
          id: 'LESSON-${DateTime.now().millisecondsSinceEpoch}',
          contractId: _selectedContract?.id,
          startDateTime: startDateTimes.first,
          duration: durationStr,
          isConfirmed: true,
          summary: summaryText.isNotEmpty ? summaryText : null,
          description: _descriptionController.text.isNotEmpty
              ? _descriptionController.text.trim()
              : null,
          location: null,
          amount: calculatedAmount,
          isBilled: false,
          invoiceNumber: null,
          invoiceDate: null,
          isPaid: false,
        );
        await _supabaseService.insertLesson(lesson);
      } else {
        const uuid = Uuid();
        final lessons = startDateTimes
            .map(
              (dt) => Lesson(
                id: uuid.v4(),
                contractId: _selectedContract?.id,
                startDateTime: dt,
                duration: durationStr,
                isConfirmed: true,
                summary: summaryText.isNotEmpty ? summaryText : null,
                description: _descriptionController.text.isNotEmpty
                    ? _descriptionController.text.trim()
                    : null,
                location: null,
                amount: calculatedAmount,
                isBilled: false,
                invoiceNumber: null,
                invoiceDate: null,
                isPaid: false,
              ),
            )
            .toList();
        await _supabaseService.insertLessonsBatch(lessons);
      }

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _lastError = 'Errore salvataggio:\n${e.toString()}');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Modifica Lezione' : 'Nuova Lezione'),
      ),
      body: _isLoadingData
          ? const Center(child: CircularProgressIndicator())
          : _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ResponsiveLayout.constrainedWidth(
      SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Banner errore permanente a schermo
              if (_lastError != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    border: Border.all(
                      color: colorScheme.error.withValues(alpha: 0.3),
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: colorScheme.error,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _lastError!,
                          style: TextStyle(
                            color: colorScheme.onErrorContainer,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              DropdownButtonFormField<Contract?>(
                key: ValueKey(_selectedContract?.id),
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Contratto (opzionale)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.business),
                ),
                initialValue: _selectedContract,
                items: [
                  const DropdownMenuItem<Contract?>(
                    value: null,
                    child: Text('Nessun contratto'),
                  ),
                  ..._contracts.map(
                    (c) => DropdownMenuItem<Contract?>(
                      value: c,
                      child: Text(
                        c.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (val) => setState(() => _selectedContract = val),
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  return Autocomplete<String>(
                    initialValue: TextEditingValue(
                      text: _summaryController.text,
                    ),
                    optionsBuilder: (TextEditingValue textEditingValue) {
                      final query = textEditingValue.text.trim().toLowerCase();
                      if (query.isEmpty) {
                        return const Iterable<String>.empty();
                      }
                      return _uniqueSummaries.where((String option) {
                        return option.toLowerCase().contains(query);
                      });
                    },
                    onSelected: (String selection) {
                      _summaryController.text = selection;
                      if (_activeSummaryController != null) {
                        _activeSummaryController!.text = selection;
                      }
                    },
                    optionsViewBuilder:
                        (
                          BuildContext context,
                          AutocompleteOnSelected<String> onSelected,
                          Iterable<String> options,
                        ) {
                          return Align(
                            alignment: Alignment.topLeft,
                            child: Material(
                              elevation: 4.0,
                              borderRadius: BorderRadius.circular(8),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: 200,
                                  maxWidth: constraints.maxWidth,
                                ),
                                child: ListView.separated(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  shrinkWrap: true,
                                  itemCount: options.length,
                                  separatorBuilder: (_, _) => const Divider(
                                    height: 1,
                                    indent: 16,
                                    endIndent: 16,
                                  ),
                                  itemBuilder: (context, index) {
                                    final option = options.elementAt(index);
                                    return ListTile(
                                      dense: true,
                                      leading: const Icon(
                                        Icons.history,
                                        size: 20,
                                      ),
                                      title: Text(
                                        option,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onTap: () => onSelected(option),
                                    );
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                    fieldViewBuilder:
                        (
                          BuildContext context,
                          TextEditingController fieldTextEditingController,
                          FocusNode fieldFocusNode,
                          VoidCallback onFieldSubmitted,
                        ) {
                          _activeSummaryController = fieldTextEditingController;
                          return TextFormField(
                            controller: fieldTextEditingController,
                            focusNode: fieldFocusNode,
                            decoration: const InputDecoration(
                              labelText: 'Oggetto (es. Docenza Base)',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.title),
                            ),
                            onFieldSubmitted: (_) => onFieldSubmitted(),
                          );
                        },
                  );
                },
              ),
              const SizedBox(height: 16),

              // Row per la Durata
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _hoursController,
                      decoration: const InputDecoration(
                        labelText: 'Ore',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.schedule),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (val) {
                        if (val == null || val.isEmpty) return 'Req';
                        final parsed = int.tryParse(val);
                        if (parsed == null || parsed < 0) {
                          return 'Valore non valido';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _minutesController,
                      decoration: const InputDecoration(
                        labelText: 'Minuti',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (val) {
                        if (val == null || val.isEmpty) return 'Req';
                        final parsed = int.tryParse(val);
                        if (parsed == null || parsed < 0 || parsed >= 60) {
                          return '0-59';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _selectDate,
                      icon: Icon(
                        _isEditing ? Icons.calendar_today : Icons.calendar_month,
                      ),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _isEditing || _selectedDates.length == 1
                              ? '${_startDate.day}/${_startDate.month}/${_startDate.year}'
                              : '${_selectedDates.length} giorni',
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _selectTime,
                      icon: const Icon(Icons.access_time),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_startTime.format(context), maxLines: 1),
                      ),
                    ),
                  ),
                ],
              ),
              if (!_isEditing) ...[
                const SizedBox(height: 14),
                _buildSelectedDatesSection(context),
              ],
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _isSaving ? null : _saveLesson,
                  child: _isSaving
                      ? CircularProgressIndicator(color: colorScheme.onPrimary)
                      : Text(
                          _isEditing
                              ? 'SALVA MODIFICHE'
                              : _selectedDates.length > 1
                              ? 'REGISTRA ${_selectedDates.length} LEZIONI'
                              : 'REGISTRA LEZIONE',
                          style: const TextStyle(fontSize: 16),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
      maxWidth: ResponsiveLayout.kMaxFormWidth,
    );
  }

  Widget _buildSelectedDatesSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final chipDateFormat = DateFormat('EEE dd/MM', 'it_IT');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selectedDates.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Giorni selezionati (${_selectedDates.length})',
              style: textTheme.labelMedium?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_selectedDates.length > 1)
              ..._selectedDates.map(
                (date) => InputChip(
                  label: Text(chipDateFormat.format(date)),
                  onDeleted: _selectedDates.length > 1
                      ? () {
                          setState(() {
                            _selectedDates.remove(date);
                            _startDate = _selectedDates.first;
                          });
                        }
                      : null,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ActionChip(
              avatar: Icon(
                Icons.date_range_outlined,
                size: 18,
                color: colorScheme.primary,
              ),
              label: Text(
                _selectedDates.length > 1
                    ? 'Modifica giorni'
                    : 'Aggiungi altri giorni',
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: _selectDate,
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ],
    );
  }
}
