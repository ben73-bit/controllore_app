import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';
import '../models/contract.dart';
import '../models/lesson.dart';
import '../services/realtime_sync_service.dart';
import '../services/supabase_service.dart';
import '../utils/ics_parser.dart';
import '../widgets/responsive_layout.dart';
import 'add_lesson_screen.dart';
import 'import_lessons_screen.dart';

class LessonsScreen extends StatefulWidget {
  /// Se passato, pre-seleziona questo contratto nel filtro.
  final Contract? initialContract;

  const LessonsScreen({super.key, this.initialContract});

  @override
  State<LessonsScreen> createState() => _LessonsScreenState();
}

class _LessonsScreenState extends State<LessonsScreen> {
  final SupabaseService _service = SupabaseService();
  StreamSubscription<void>? _realtimeSub;

  bool _isLoading = true;
  List<Lesson> _lessons = [];
  List<Contract> _contracts = [];

  // Filtri attivi
  Contract? _selectedContract;
  DateTime? _selectedMonth; // null = tutti i mesi

  // Selezione multipla
  bool _isSelectionMode = false;
  final Set<String> _selectedLessonIds = {};

  // Statistiche calcolate sulle lezioni filtrate
  double _filteredHours = 0;
  double _filteredAmount = 0;

  @override
  void initState() {
    super.initState();
    _selectedContract = widget.initialContract;
    _loadAll();
    _realtimeSub = RealtimeSyncService.instance.onAnyDataChanged.listen((_) {
      _refreshData();
    });
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _isLoading = true);
    try {
      if (_contracts.isEmpty) {
        _contracts = await _service.getContracts();
      }
      await _applyFilters();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _refreshData() async {
    try {
      final contracts = await _service.getContracts();
      if (mounted) {
        setState(() => _contracts = contracts);
      }
      await _applyFilters();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Errore durante l\'aggiornamento: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _applyFilters() async {
    final from = _selectedMonth != null
        ? DateTime(_selectedMonth!.year, _selectedMonth!.month, 1)
        : null;
    final to = _selectedMonth != null
        ? DateTime(_selectedMonth!.year, _selectedMonth!.month + 1, 1)
        : null;

    final lessons = await _service.getLessonsFiltered(
      contractId: _selectedContract?.id,
      from: from,
      to: to,
    );

    double hours = 0;
    double amount = 0;
    for (final l in lessons) {
      final parts = l.duration.split(':');
      if (parts.length >= 2) {
        hours +=
            (int.tryParse(parts[0]) ?? 0) +
            (int.tryParse(parts[1]) ?? 0) / 60.0;
      }
      amount += l.amount ?? 0;
    }

    if (mounted) {
      setState(() {
        _lessons = lessons;
        _filteredHours = hours;
        _filteredAmount = amount;
      });
    }
  }

  void _prevMonth() {
    final m = _selectedMonth ?? DateTime.now();
    setState(() => _selectedMonth = DateTime(m.year, m.month - 1, 1));
    _applyFilters();
  }

  void _nextMonth() {
    if (_selectedMonth == null) return;
    final next = DateTime(_selectedMonth!.year, _selectedMonth!.month + 1, 1);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month, 1))) return;
    setState(() => _selectedMonth = next);
    _applyFilters();
  }

  String _contractLabel(Contract c) {
    if (c.contractNumber != null && c.contractNumber!.isNotEmpty) {
      return '${c.companyName} · ${c.contractNumber}';
    }
    return c.companyName;
  }

  // ---- Selezione Multipla & Azioni Batch ----

  void _toggleSelectionMode() {
    setState(() {
      _isSelectionMode = !_isSelectionMode;
      if (!_isSelectionMode) {
        _selectedLessonIds.clear();
      }
    });
  }

  void _toggleLessonSelection(String lessonId) {
    setState(() {
      if (_selectedLessonIds.contains(lessonId)) {
        _selectedLessonIds.remove(lessonId);
      } else {
        _selectedLessonIds.add(lessonId);
      }
      if (_selectedLessonIds.isEmpty) {
        _isSelectionMode = false;
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedLessonIds.length == _lessons.length) {
        _selectedLessonIds.clear();
        _isSelectionMode = false;
      } else {
        _selectedLessonIds.clear();
        _selectedLessonIds.addAll(_lessons.map((l) => l.id));
      }
    });
  }

  Future<void> _assignContractToSelected() async {
    if (_selectedLessonIds.isEmpty || _contracts.isEmpty) return;

    final selectedLessons = _lessons
        .where((l) => _selectedLessonIds.contains(l.id))
        .toList();

    final chosenContract = await showDialog<Contract>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Assegna Contratto'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _contracts.length,
            itemBuilder: (ctx, i) {
              final c = _contracts[i];
              return ListTile(
                title: Text(c.displayName),
                onTap: () => Navigator.pop(ctx, c),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
        ],
      ),
    );

    if (chosenContract != null) {
      setState(() => _isLoading = true);
      try {
        await _service.assignContractToLessons(
          lessons: selectedLessons,
          contract: chosenContract,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Contratto assegnato a ${selectedLessons.length} lezioni.',
              ),
              backgroundColor: Colors.green,
            ),
          );
        }
        if (mounted) {
          setState(() {
            _isSelectionMode = false;
            _selectedLessonIds.clear();
          });
        }
        await _applyFilters();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Errore: $e'), backgroundColor: Colors.red),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _deleteSelectedLessons() async {
    if (_selectedLessonIds.isEmpty) return;

    final count = _selectedLessonIds.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Elimina Lezioni'),
        content: Text('Eliminare $count lezioni selezionate?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _isLoading = true);
      try {
        await _service.deleteLessonsBatch(_selectedLessonIds.toList());
        if (mounted) {
          setState(() {
            _isSelectionMode = false;
            _selectedLessonIds.clear();
          });
        }
        await _applyFilters();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Errore: $e'), backgroundColor: Colors.red),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  // ---- Build UI ----

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final currency = NumberFormat.simpleCurrency(locale: 'it_IT');

    return Scaffold(
      appBar: _isSelectionMode
          ? AppBar(
              backgroundColor: colorScheme.primaryContainer,
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _toggleSelectionMode,
              ),
              title: Text('${_selectedLessonIds.length} selezionate'),
              actions: [
                IconButton(
                  icon: Icon(
                    _selectedLessonIds.length == _lessons.length
                        ? Icons.deselect
                        : Icons.select_all,
                  ),
                  onPressed: _toggleSelectAll,
                  tooltip: 'Seleziona tutte',
                ),
                IconButton(
                  icon: const Icon(Icons.assignment_ind),
                  onPressed: _selectedLessonIds.isNotEmpty
                      ? _assignContractToSelected
                      : null,
                  tooltip: 'Assegna contratto',
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: _selectedLessonIds.isNotEmpty
                      ? _deleteSelectedLessons
                      : null,
                  tooltip: 'Elimina selezionate',
                ),
              ],
            )
          : AppBar(
              title: const Text('Le Mie Lezioni'),
              actions: [
                if (_selectedContract != null || _selectedMonth != null)
                  IconButton(
                    onPressed: () {
                      setState(() {
                        _selectedContract = null;
                        _selectedMonth = null;
                      });
                      _applyFilters();
                    },
                    icon: const Icon(Icons.filter_alt_off),
                    tooltip: 'Resetta filtri',
                  ),
                if (_lessons.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.checklist),
                    onPressed: () => setState(() => _isSelectionMode = true),
                  ),
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'import_ics') await _pickAndImportIcs();
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'import_ics',
                      child: Row(
                        children: [
                          Icon(Icons.upload_file, size: 20),
                          SizedBox(width: 8),
                          Text('Importa da .ics'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop =
              constraints.maxWidth >= ResponsiveLayout.kDesktopBreakpoint;
          final column = Column(
            children: [
              _buildFilterPanel(colorScheme, textTheme),
              if (!_isLoading)
                _buildSummaryBar(colorScheme, textTheme, currency),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: _refreshData,
                        child: _lessons.isEmpty
                            ? _buildEmpty(colorScheme, textTheme)
                            : _buildGroupedList(
                                colorScheme,
                                textTheme,
                                currency,
                              ),
                      ),
              ),
            ],
          );

          if (isDesktop) {
            return ResponsiveLayout.constrainedWidth(column);
          }
          return column;
        },
      ),
      floatingActionButton: _isSelectionMode
          ? null
          : FloatingActionButton.extended(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AddLessonScreen()),
                ).then((added) {
                  if (added == true) _loadAll();
                });
              },
              icon: const Icon(Icons.add),
              label: const Text('Nuova Lezione'),
            ),
    );
  }

  // --- Altri widget di supporto (Pannello filtri, Summary, Empty) ---
  // (Mantengo la logica che hai già scritto ma pulita)

  Widget _buildFilterPanel(ColorScheme colorScheme, TextTheme textTheme) {
    final now = DateTime.now();
    final isCurrentMonth =
        _selectedMonth != null &&
        _selectedMonth!.year == now.year &&
        _selectedMonth!.month == now.month;
    final hasActiveFilters =
        _selectedContract != null || _selectedMonth != null;

    return Container(
      color: colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        children: [
          DropdownButtonFormField<String?>(
            key: ValueKey(_selectedContract?.id),
            initialValue: _contracts.any((c) => c.id == _selectedContract?.id)
                ? _selectedContract?.id
                : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Contratto',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              prefixIcon: const Icon(Icons.assignment_outlined, size: 20),
            ),
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('Tutti i contratti'),
              ),
              ..._contracts.map(
                (c) => DropdownMenuItem(
                  value: c.id,
                  child: Text(
                    c.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: (id) {
              setState(
                () => _selectedContract = id == null
                    ? null
                    : _contracts.firstWhere((c) => c.id == id),
              );
              _applyFilters();
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        selected: _selectedMonth == null,
                        label: const Text('Tutti i mesi'),
                        onSelected: (_) {
                          setState(() => _selectedMonth = null);
                          _applyFilters();
                        },
                      ),
                      const SizedBox(width: 8),
                      if (_selectedMonth != null) ...[
                        IconButton(
                          icon: const Icon(Icons.chevron_left),
                          onPressed: _prevMonth,
                        ),
                        Text(
                          DateFormat(
                            'MMMM yyyy',
                            'it_IT',
                          ).format(_selectedMonth!),
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right),
                          onPressed: isCurrentMonth ? null : _nextMonth,
                        ),
                      ] else
                        ActionChip(
                          label: const Text('Scegli mese corrente'),
                          onPressed: () {
                            setState(
                              () => _selectedMonth = DateTime(
                                now.year,
                                now.month,
                                1,
                              ),
                            );
                            _applyFilters();
                          },
                        ),
                    ],
                  ),
                ),
              ),
              if (hasActiveFilters)
                IconButton(
                  icon: const Icon(Icons.filter_alt_off),
                  color: colorScheme.error,
                  onPressed: () {
                    setState(() {
                      _selectedContract = null;
                      _selectedMonth = null;
                    });
                    _applyFilters();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryBar(
    ColorScheme colorScheme,
    TextTheme textTheme,
    NumberFormat currency,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      color: colorScheme.primary.withValues(alpha: 0.05),
      child: Row(
        children: [
          Text(
            '${_lessons.length} lezioni',
            style: textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: 16),
          Text(
            '${_filteredHours.toStringAsFixed(1)} h',
            style: textTheme.labelMedium,
          ),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              currency.format(_filteredAmount),
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: Colors.green.shade700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, List<Lesson>> _groupByMonth(List<Lesson> lessons) {
    final map = <String, List<Lesson>>{};
    for (final l in lessons) {
      final key = DateFormat('MMMM yyyy', 'it_IT').format(l.startDateTime);
      map.putIfAbsent(key, () => []).add(l);
    }
    return map;
  }

  Widget _buildGroupedList(
    ColorScheme colorScheme,
    TextTheme textTheme,
    NumberFormat currency,
  ) {
    if (_selectedMonth != null) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        itemCount: _lessons.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) => _dismissibleLesson(
          _lessons[i],
          _buildLessonCard(_lessons[i], colorScheme, textTheme, currency),
        ),
      );
    }

    final grouped = _groupByMonth(_lessons);
    final keys = grouped.keys.toList();

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      itemCount: keys.length,
      itemBuilder: (_, sectionIndex) {
        final monthKey = keys[sectionIndex];
        final items = grouped[monthKey]!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                monthKey,
                style: textTheme.titleSmall?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ...items.map(
              (l) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _dismissibleLesson(
                  l,
                  _buildLessonCard(l, colorScheme, textTheme, currency),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLessonCard(
    Lesson lesson,
    ColorScheme colorScheme,
    TextTheme textTheme,
    NumberFormat currency,
  ) {
    final isSelected = _selectedLessonIds.contains(lesson.id);
    final timeFormat = DateFormat('HH:mm', 'it_IT');
    final contract = _contracts.firstWhere(
      (c) => c.id == lesson.contractId,
      orElse: () => Contract(
        id: null,
        companyName: '—',
        hourlyRate: 0,
        startDate: DateTime.now(),
      ),
    );

    return InkWell(
      onLongPress: () {
        if (!_isSelectionMode) {
          setState(() {
            _isSelectionMode = true;
            _selectedLessonIds.add(lesson.id);
          });
        }
      },
      onTap: () {
        if (_isSelectionMode) {
          _toggleLessonSelection(lesson.id);
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => AddLessonScreen(lesson: lesson)),
          ).then((updated) {
            if (updated == true) _applyFilters();
          });
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? colorScheme.primary.withValues(alpha: 0.08)
              : colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.outline.withValues(alpha: 0.1),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            if (_isSelectionMode)
              Checkbox(
                value: isSelected,
                onChanged: (_) => _toggleLessonSelection(lesson.id),
              ),
            Container(
              width: 45,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  Text(
                    lesson.startDateTime.day.toString(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    DateFormat(
                      'MMM',
                      'it_IT',
                    ).format(lesson.startDateTime).toUpperCase(),
                    style: const TextStyle(fontSize: 10),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lesson.summary ?? 'Lezione',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${timeFormat.format(lesson.startDateTime)} · ${lesson.duration}',
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (_selectedContract == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        contract.companyName != '—'
                            ? _contractLabel(contract)
                            : 'Nessun contratto',
                        style: textTheme.labelSmall?.copyWith(
                          color: contract.companyName != '—'
                              ? colorScheme.onSurface.withValues(alpha: 0.5)
                              : Colors.orange.shade700,
                          fontStyle: contract.companyName != '—'
                              ? null
                              : FontStyle.italic,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            if (lesson.amount != null) ...[
              const SizedBox(width: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  currency.format(lesson.amount),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // --- Metodi Helper cancellati o ridotti per brevità in questa risposta ---

  Future<void> _deleteLesson(Lesson lesson) async {
    setState(() {
      _lessons.removeWhere((l) => l.id == lesson.id);
    });
    try {
      await _service.deleteLesson(lesson.id);
      await _applyFilters();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Errore eliminazione: $e'),
            backgroundColor: Colors.red,
          ),
        );
        await _applyFilters();
      }
    }
  }

  Future<bool?> _confirmDeleteLesson(Lesson lesson) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Elimina Lezione'),
        content: Text('Eliminare "${lesson.summary ?? 'Lezione'}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
  }

  Widget _dismissibleLesson(Lesson lesson, Widget child) {
    if (_isSelectionMode) return child;
    return Dismissible(
      key: Key(lesson.id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _confirmDeleteLesson(lesson),
      onDismissed: (_) => _deleteLesson(lesson),
      background: Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      child: child,
    );
  }

  Future<void> _pickAndImportIcs() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file != null) {
        final bytes = await file.readAsBytes();
        final content = utf8.decode(bytes, allowMalformed: true);
        final parsed = IcsParser.parse(content);
        if (mounted) {
          final imported = await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ImportLessonsScreen(parsedLessons: parsed),
            ),
          );
          if (imported == true) _loadAll();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Errore durante l\'importazione .ics: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildEmpty(ColorScheme colorScheme, TextTheme textTheme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Text(
                'Nessuna lezione trovata.',
                style: textTheme.bodyLarge,
              ),
            ),
          ),
        );
      },
    );
  }
}
