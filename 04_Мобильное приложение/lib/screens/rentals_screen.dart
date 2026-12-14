import 'package:flutter/material.dart';

import '../api_client.dart';
import '../utils.dart';

class RentalsScreen extends StatefulWidget {
  const RentalsScreen({super.key, required this.api, required this.isRenter});

  final ApiClient api;
  final bool isRenter;

  @override
  State<RentalsScreen> createState() => _RentalsScreenState();
}

class _RentalsScreenState extends State<RentalsScreen> {
  bool _loading = true;
  Object? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final path = widget.isRenter ? '/portal/rentals' : '/rentals?per_page=100';
      final data = await widget.api.get(path);
      final raw = data is Map<String, dynamic> ? data['items'] : null;
      _items = raw is List
          ? raw.whereType<Map<String, dynamic>>().toList(growable: false)
          : [];
    } catch (error) {
      _error = error;
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _ErrorState(error: _error!, onRetry: _load);
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            const SizedBox(height: 100),
            emptyState('Аренд нет', 'Когда появится договор, он отобразится здесь.'),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) => _RentalCard(
          rental: _items[index],
          showClient: !widget.isRenter,
          onTap: () => _showDetails(_items[index]),
        ),
      ),
    );
  }

  void _showDetails(Map<String, dynamic> rental) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rental['RentalNumber']?.toString() ?? 'Договор',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                _DetailRow(label: 'Статус', value: statusChip(rental['Status']?.toString())),
                if (rental['ClientName'] != null)
                  _DetailRow(label: 'Клиент', value: Text(rental['ClientName'].toString())),
                _DetailRow(label: 'Дата аренды', value: Text(formatDate(rental['RentalDate']))),
                _DetailRow(label: 'План возврата', value: Text(formatDate(rental['PlannedReturnDate']))),
                if (rental['ActualReturnDate'] != null)
                  _DetailRow(label: 'Факт возврата', value: Text(formatDate(rental['ActualReturnDate']))),
                _DetailRow(label: 'Сумма', value: Text(money(rental['TotalAmount']))),
                _DetailRow(label: 'Оплачено', value: Text(money(rental['PaidAmount']))),
                _DetailRow(label: 'Долг', value: Text(money(rental['DebtAmount']))),
                if (rental['Instruments'] != null)
                  _DetailRow(label: 'Инструменты', value: Text(rental['Instruments'].toString())),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RentalCard extends StatelessWidget {
  const _RentalCard({required this.rental, required this.showClient, required this.onTap});

  final Map<String, dynamic> rental;
  final bool showClient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final debt = double.tryParse('${rental['DebtAmount'] ?? 0}') ?? 0;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(3),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      rental['RentalNumber']?.toString() ?? 'Договор',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ),
                  statusChip(rental['Status']?.toString()),
                ],
              ),
              if (showClient && rental['ClientName'] != null) ...[
                const SizedBox(height: 6),
                Text(
                  rental['ClientName'].toString(),
                  style: const TextStyle(color: Color(0xFF8A8A8A)),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.calendar_today_outlined, size: 15, color: Color(0xFF8A8A8A)),
                  const SizedBox(width: 6),
                  Text(
                    '${formatDate(rental['RentalDate'])} → ${formatDate(rental['PlannedReturnDate'])}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF8A8A8A)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Сумма: ${money(rental['TotalAmount'])}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    debt > 0 ? 'Долг: ${money(debt)}' : 'Оплачено',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: debt > 0 ? const Color(0xFFFF5A5A) : const Color(0xFF35A97B),
                    ),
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

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: const TextStyle(color: Color(0xFF8A8A8A))),
          ),
          Expanded(child: value),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 48, color: Color(0xFFFF5A5A)),
            const SizedBox(height: 12),
            Text('$error', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Повторить')),
          ],
        ),
      ),
    );
  }
}
