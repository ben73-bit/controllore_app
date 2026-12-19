import 'package:material_ui/material_ui.dart';
import '../models/contract.dart';
import '../models/lesson.dart';
import '../services/supabase_service.dart';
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

  @override
  void initState() {
    super.initState();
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
        if (_isEditing) {
          // Seleziona il contratto associato alla lezione da modificare
          try {
            _selectedContract = _contracts.firstWhere(
              (c) => c.id == widget.lesson!.contractId,
            );
          } catch (_) {
            if (_contracts.isNotEmpty) {
              _selectedContract = _contracts.first;
            }
          }
        } else {
          if (_contracts.isNotEmpty) {
            _selectedContract = _contracts.first;
          }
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
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked != null) {
      setState(() => _startDate = picked);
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
    if (_selectedContract == null) {
      setState(() => _lastError = 'Seleziona un contratto.');
      return;
    }

    final h = int.tryParse(_hoursController.text) ?? 0;
    final m = int.tryParse(_minutesController.text) ?? 0;
    if (h == 0 && m == 0) {
      setState(
        () => _lastError = 'Inserisci una durata valida (almeno 1 minuto).',
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final finalDateTime = DateTime(
        _startDate.year,
        _startDate.month,
        _startDate.day,
        _startTime.hour,
        _startTime.minute,
      );
      final durationStr =
          '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:00';

      // ── Controllo sovrapposizione oraria ──────────────────────────────────
      final overlapping = await _supabaseService.checkOverlap(
        start: finalDateTime,
        duration: durationStr,
        excludeId: _isEditing ? widget.lesson!.id : null,
      );
      if (overlapping) {
        if (!mounted) return;
        setState(() => _isSaving = false);
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(
              Icons.warning_amber_rounded,
              color: Colors.orange,
              size: 40,
            ),
            title: const Text('Sovrapposizione Oraria'),
            content: const Text(
              'Attenzione: esiste già una lezione pianificata in questo '
              'intervallo orario. Controlla gli orari.',
            ),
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
      final calculatedAmount =
          totalHoursDecimal * _selectedContract!.hourlyRate;

      final summaryText =
          (_activeSummaryController?.text ?? _summaryController.text).trim();

      final lesson = Lesson(
        id: _isEditing
            ? widget.lesson!.id
            : 'LESSON-${DateTime.now().millisecondsSinceEpoch}',
        contractId: _selectedContract!.id!,
        startDateTime: finalDateTime,
        duration: durationStr,
        isConfirmed: _isEditing ? widget.lesson!.isConfirmed : true,
        summary: summaryText.isNotEmpty ? summaryText : null,
        description: _descriptionController.text.isNotEmpty
            ? _descriptionController.text.trim()
            : (_isEditing ? widget.lesson!.description : null),
        location: _isEditing ? widget.lesson!.location : null,
        amount: calculatedAmount,
        isBilled: _isEditing ? widget.lesson!.isBilled : false,
        invoiceNumber: _isEditing ? widget.lesson!.invoiceNumber : null,
        invoiceDate: _isEditing ? widget.lesson!.invoiceDate : null,
        isPaid: _isEditing ? widget.lesson!.isPaid : false,
      );

      if (_isEditing) {
        await _supabaseService.updateLesson(lesson);
      } else {
        // Usa il service per garantire che user_id sia sempre incluso (RLS)
        await _supabaseService.insertLesson(lesson);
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
          : _contracts.isEmpty
          ? _buildNoContracts(context)
          : _buildForm(context),
    );
  }

  Widget _buildNoContracts(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.warning, size: 64, color: Colors.orange),
            const SizedBox(height: 16),
            const Text(
              'Devi creare almeno un contratto prima di inserire lezioni!',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Indietro'),
            ),
          ],
        ),
      ),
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
              DropdownButtonFormField<Contract>(
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Seleziona Contratto',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.business),
                ),
                initialValue: _selectedContract,
                items: _contracts
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text(
                          c.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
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
                      icon: const Icon(Icons.calendar_today),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${_startDate.day}/${_startDate.month}/${_startDate.year}',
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
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _isSaving ? null : _saveLesson,
                  child: _isSaving
                      ? CircularProgressIndicator(color: colorScheme.onPrimary)
                      : Text(
                          _isEditing ? 'SALVA MODIFICHE' : 'REGISTRA LEZIONE',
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
}
