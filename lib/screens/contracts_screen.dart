import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../models/contract.dart';
import '../services/realtime_sync_service.dart';
import '../services/supabase_service.dart';
import '../widgets/responsive_layout.dart';
import 'add_contract_screen.dart';
import 'contract_detail_screen.dart';

class ContractsScreen extends StatefulWidget {
  const ContractsScreen({super.key});

  @override
  State<ContractsScreen> createState() => _ContractsScreenState();
}

class _ContractsScreenState extends State<ContractsScreen> {
  final SupabaseService _supabaseService = SupabaseService();
  StreamSubscription<void>? _realtimeSub;
  bool _isLoading = true;
  List<Contract> _contracts = [];

  @override
  void initState() {
    super.initState();
    _loadContracts();
    _realtimeSub = RealtimeSyncService.instance.onAnyDataChanged.listen((_) {
      _loadContracts(silent: true);
    });
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    super.dispose();
  }

  Future<void> _loadContracts({bool silent = false}) async {
    if (!silent) {
      setState(() => _isLoading = true);
    }
    try {
      final contracts = await _supabaseService.getContracts();
      if (!mounted) return;
      setState(() {
        _contracts = contracts;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore nel caricamento dei contratti: $e')),
        );
      }
    } finally {
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }

  Future<bool?> _confirmDelete(Contract contract) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(
          Icons.warning_amber_rounded,
          color: Colors.red,
          size: 40,
        ),
        title: const Text('Elimina Contratto'),
        content: RichText(
          textAlign: TextAlign.center,
          text: TextSpan(
            style: Theme.of(context).textTheme.bodyMedium,
            children: [
              const TextSpan(
                text: 'Sei sicuro di voler eliminare il contratto con ',
              ),
              TextSpan(
                text: contract.companyName,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const TextSpan(
                text: '?\n\nTutte le lezioni associate verranno eliminate.',
              ),
            ],
          ),
        ),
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
  }

  Future<void> _deleteContract(Contract contract) async {
    setState(() {
      _contracts.removeWhere((c) => c.id == contract.id);
    });
    try {
      await _supabaseService.deleteContract(contract.id!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Contratto "${contract.companyName}" eliminato.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Errore eliminazione: $e'),
            backgroundColor: Colors.red,
          ),
        );
        _loadContracts(); // ricarica per ripristinare la card
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('I Miei Contratti')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _contracts.isEmpty
          ? _buildEmptyState(textTheme)
          : RefreshIndicator(
              onRefresh: _loadContracts,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktop =
                      constraints.maxWidth >=
                      ResponsiveLayout.kDesktopBreakpoint;

                  if (isDesktop) {
                    return ResponsiveLayout.constrainedWidth(
                      GridView.builder(
                        padding: const EdgeInsets.all(32),
                        physics: const AlwaysScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 580,
                              mainAxisExtent: 245,
                              crossAxisSpacing: 20,
                              mainAxisSpacing: 20,
                            ),
                        itemCount: _contracts.length,
                        itemBuilder: (context, index) {
                          final contract = _contracts[index];
                          return _buildContractCard(
                            contract,
                            textTheme,
                            colorScheme,
                          );
                        },
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.all(24.0),
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: _contracts.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 16),
                    itemBuilder: (context, index) {
                      final contract = _contracts[index];
                      return Dismissible(
                        key: Key(contract.id ?? index.toString()),
                        direction: DismissDirection.endToStart,
                        confirmDismiss: (_) => _confirmDelete(contract),
                        onDismissed: (_) => _deleteContract(contract),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 24),
                          decoration: BoxDecoration(
                            color: Colors.red.shade600,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.delete_outline,
                                color: Colors.white,
                                size: 28,
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Elimina',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        child: _buildContractCard(
                          contract,
                          textTheme,
                          colorScheme,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const AddContractScreen()),
          ).then((added) {
            if (added == true) {
              _loadContracts();
            }
          });
        },
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildEmptyState(TextTheme textTheme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_open,
            size: 64,
            color: Colors.grey.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text('Nessun contratto trovato.', style: textTheme.titleMedium),
        ],
      ),
    );
  }

  Widget _buildContractCard(
    Contract contract,
    TextTheme textTheme,
    ColorScheme colorScheme,
  ) {
    final formatCurrency = NumberFormat.simpleCurrency(locale: 'it_IT');
    final formatDate = DateFormat('dd MMM yyyy', 'it_IT');

    // Calcolo progresso ore
    double progress = 0.0;
    if (contract.totalHoursLimit != null && contract.totalHoursLimit! > 0) {
      final billed = contract.billedHours ?? 0;
      progress = (billed / contract.totalHoursLimit!).clamp(0.0, 1.0);
    }

    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ContractDetailScreen(contract: contract),
          ),
        ).then((_) => _loadContracts());
      },
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 15,
              offset: const Offset(0, 5),
            ),
          ],
          border: Border.all(
            color: colorScheme.primary.withValues(alpha: 0.05),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Card: Azienda, Status e pulsante Modifica
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    contract.companyName,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // Pulsante Modifica
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            AddContractScreen(contract: contract),
                      ),
                    ).then((updated) {
                      if (updated == true) _loadContracts();
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Modifica',
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (contract.contractNumber != null)
              Text(
                'Rif: ${contract.contractNumber}',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.5),
                ),
              ),

            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1),
            ),

            // Dettagli Tariffe e Date
            Row(
              children: [
                Expanded(
                  child: _buildDetailItem(
                    Icons.payments_outlined,
                    'Tariffa',
                    '${formatCurrency.format(contract.hourlyRate)}/h',
                    textTheme,
                    colorScheme,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildDetailItem(
                    Icons.calendar_today_outlined,
                    'Inizio',
                    formatDate.format(contract.startDate),
                    textTheme,
                    colorScheme,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // Progress Bar Ore
            if (contract.totalHoursLimit != null &&
                contract.totalHoursLimit! > 0) ...[
              Builder(
                builder: (context) {
                  final billed = contract.billedHours ?? 0.0;
                  final limit = contract.totalHoursLimit!;
                  final billedStr = billed.toStringAsFixed(
                    billed.truncateToDouble() == billed ? 0 : 1,
                  );
                  final limitStr = limit.toStringAsFixed(
                    limit.truncateToDouble() == limit ? 0 : 1,
                  );
                  final percent = (progress * 100).toInt();

                  return Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Ore Fatturate: $billedStr / $limitStr h',
                              style: textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$percent%',
                            style: textTheme.bodySmall?.copyWith(
                              color: progress >= 1.0
                                  ? Colors.green.shade700
                                  : colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 8,
                          backgroundColor: colorScheme.primary.withValues(
                            alpha: 0.1,
                          ),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            progress >= 1.0
                                ? Colors.green.shade600
                                : colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ] else ...[
              Text(
                'Nessun limite ore impostato.',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ],
          ],
        ),
      ), // chiude Container
    ); // chiude InkWell
  }

  Widget _buildDetailItem(
    IconData icon,
    String label,
    String value,
    TextTheme textTheme,
    ColorScheme colorScheme,
  ) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorScheme.secondary.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 20, color: colorScheme.secondary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.5),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
