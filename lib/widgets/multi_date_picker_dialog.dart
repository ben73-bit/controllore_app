import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Dialog calendario Material 3 per selezionare una o più date.
class MultiDatePickerDialog extends StatefulWidget {
  final List<DateTime> initialDates;
  final DateTime firstDate;
  final DateTime lastDate;

  const MultiDatePickerDialog({
    super.key,
    required this.initialDates,
    required this.firstDate,
    required this.lastDate,
  });

  @override
  State<MultiDatePickerDialog> createState() => _MultiDatePickerDialogState();
}

class _MultiDatePickerDialogState extends State<MultiDatePickerDialog> {
  static const List<String> _weekdayLabels = [
    'L',
    'M',
    'M',
    'G',
    'V',
    'S',
    'D',
  ];

  late DateTime _displayedMonth;
  late final Set<DateTime> _selectedDates;

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    _selectedDates = widget.initialDates.map(_dateOnly).toSet();
    final anchor = _selectedDates.isNotEmpty
        ? (_selectedDates.toList()..sort()).first
        : DateTime.now();
    _displayedMonth = DateTime(anchor.year, anchor.month, 1);
  }

  void _prevMonth() {
    final prev = DateTime(_displayedMonth.year, _displayedMonth.month - 1, 1);
    final minMonth = DateTime(widget.firstDate.year, widget.firstDate.month, 1);
    if (!prev.isBefore(minMonth)) {
      setState(() => _displayedMonth = prev);
    }
  }

  void _nextMonth() {
    final next = DateTime(_displayedMonth.year, _displayedMonth.month + 1, 1);
    final maxMonth = DateTime(widget.lastDate.year, widget.lastDate.month, 1);
    if (!next.isAfter(maxMonth)) {
      setState(() => _displayedMonth = next);
    }
  }

  void _toggleDate(DateTime date) {
    final normalized = _dateOnly(date);
    setState(() {
      if (_selectedDates.contains(normalized)) {
        _selectedDates.remove(normalized);
      } else {
        _selectedDates.add(normalized);
      }
    });
  }

  String _monthTitle(DateTime month) {
    final raw = DateFormat('MMMM yyyy', 'it_IT').format(month);
    if (raw.isEmpty) return raw;
    return raw[0].toUpperCase() + raw.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final today = _dateOnly(DateTime.now());

    final daysInMonth = DateUtils.getDaysInMonth(
      _displayedMonth.year,
      _displayedMonth.month,
    );
    // DateTime.weekday: 1 = Lunedì ... 7 = Domenica -> offset 0..6
    final leadingEmptyCells =
        DateTime(_displayedMonth.year, _displayedMonth.month, 1).weekday - 1;
    final totalCells = leadingEmptyCells + daysInMonth;
    final rowCount = (totalCells / 7).ceil();

    final count = _selectedDates.length;
    final countLabel = count == 0
        ? 'Seleziona almeno un giorno'
        : count == 1
        ? '1 giorno selezionato'
        : '$count giorni selezionati';

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Intestazione con titolo e conteggio
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Seleziona i giorni',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          countLabel,
                          style: textTheme.bodySmall?.copyWith(
                            color: count > 0
                                ? colorScheme.primary
                                : colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (count > 0)
                    TextButton(
                      onPressed: () => setState(() => _selectedDates.clear()),
                      child: const Text('Svuota'),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Navigazione mese
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Mese precedente',
                    onPressed: _prevMonth,
                  ),
                  Expanded(
                    child: Text(
                      _monthTitle(_displayedMonth),
                      textAlign: TextAlign.center,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Mese successivo',
                    onPressed: _nextMonth,
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Intestazione giorni della settimana (Lun - Dom)
              Row(
                children: _weekdayLabels
                    .map(
                      (label) => Expanded(
                        child: Center(
                          child: Text(
                            label,
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),

              // Griglia dei giorni del mese
              ...List.generate(rowCount, (rowIndex) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: List.generate(7, (colIndex) {
                      final cellIndex = rowIndex * 7 + colIndex;
                      final dayNum = cellIndex - leadingEmptyCells + 1;
                      if (dayNum < 1 || dayNum > daysInMonth) {
                        return const Expanded(child: SizedBox(height: 40));
                      }

                      final date = DateTime(
                        _displayedMonth.year,
                        _displayedMonth.month,
                        dayNum,
                      );
                      final isSelected = _selectedDates.contains(date);
                      final isToday = date == today;
                      final isDisabled =
                          date.isBefore(_dateOnly(widget.firstDate)) ||
                          date.isAfter(_dateOnly(widget.lastDate));

                      return Expanded(
                        child: Center(
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: isDisabled ? null : () => _toggleDate(date),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected
                                    ? colorScheme.primary
                                    : Colors.transparent,
                                border: isToday && !isSelected
                                    ? Border.all(
                                        color: colorScheme.primary,
                                        width: 1.5,
                                      )
                                    : null,
                              ),
                              child: Text(
                                '$dayNum',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: isDisabled
                                      ? colorScheme.onSurface.withValues(
                                          alpha: 0.3,
                                        )
                                      : isSelected
                                      ? colorScheme.onPrimary
                                      : isToday
                                      ? colorScheme.primary
                                      : colorScheme.onSurface,
                                  fontWeight: isSelected || isToday
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                );
              }),

              const SizedBox(height: 16),

              // Azioni
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Annulla'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: count == 0
                        ? null
                        : () {
                            final sorted = _selectedDates.toList()..sort();
                            Navigator.pop(context, sorted);
                          },
                    child: Text(count > 1 ? 'Conferma ($count)' : 'Conferma'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
