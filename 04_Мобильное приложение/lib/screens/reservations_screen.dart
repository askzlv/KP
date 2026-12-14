import 'package:flutter/material.dart';

import '../api_client.dart';
import '../utils.dart';
import 'reservation_form_screen.dart';

class ReservationsScreen extends StatefulWidget {
  const ReservationsScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends State<ReservationsScreen> {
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
      final data = await widget.api.get('/portal/reservations');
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

  Future<void> _create() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ReservationFormScreen(api: widget.api),
      ),
    );
    if (result == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$_error', textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        OutlinedButton(onPressed: _load, child: const Text('Повторить')),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 90),
                            emptyState('Броней нет', 'Создайте заявку на бронирование инструмента.'),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _items.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) => _ReservationCard(item: _items[index]),
                        ),
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('Забронировать'),
      ),
    );
  }
}

class _ReservationCard extends StatelessWidget {
  const _ReservationCard({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item['InstrumentName']?.toString() ?? 'Инструмент',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                statusChip(item['Status']?.toString()),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${item['InventoryNumber'] ?? '—'} · ${item['CategoryName'] ?? '—'}',
              style: const TextStyle(color: Color(0xFF8A8A8A), fontSize: 12),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.date_range_outlined, size: 15, color: Color(0xFF8A8A8A)),
                const SizedBox(width: 6),
                Text(
                  '${formatDate(item['StartDate'])} — ${formatDate(item['EndDate'])}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF8A8A8A)),
                ),
              ],
            ),
            if (item['Comment'] != null && '${item['Comment']}'.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${item['Comment']}', style: const TextStyle(fontSize: 13, height: 1.35)),
            ],
          ],
        ),
      ),
    );
  }
}
