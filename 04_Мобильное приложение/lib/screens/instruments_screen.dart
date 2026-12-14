import 'package:flutter/material.dart';

import '../api_client.dart';
import '../utils.dart';
import 'reservation_form_screen.dart';

class InstrumentsScreen extends StatefulWidget {
  const InstrumentsScreen({super.key, required this.api, required this.isRenter});

  final ApiClient api;
  final bool isRenter;

  @override
  State<InstrumentsScreen> createState() => _InstrumentsScreenState();
}

class _InstrumentsScreenState extends State<InstrumentsScreen> {
  bool _loading = true;
  Object? _error;
  List<Map<String, dynamic>> _items = [];
  String _search = '';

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
      final path = widget.isRenter ? '/portal/instruments' : '/instruments?per_page=100';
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

  List<Map<String, dynamic>> get _filtered {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) {
      return _items;
    }
    return _items.where((item) {
      final haystack = [
        item['InstrumentName'],
        item['InventoryNumber'],
        item['CategoryName'],
        item['ManufacturerName'],
        item['ModelName'],
      ].whereType<Object>().join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 48, color: Color(0xFFFF5A5A)),
              const SizedBox(height: 12),
              Text('$_error', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: _load, child: const Text('Повторить')),
            ],
          ),
        ),
      );
    }
    final items = _filtered;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            onChanged: (value) => setState(() => _search = value),
            decoration: const InputDecoration(
              hintText: 'Поиск по названию, номеру, категории',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: items.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      emptyState('Инструментов нет', 'Измените запрос или обновите список.'),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _InstrumentCard(
                      instrument: items[index],
                      isRenter: widget.isRenter,
                      onTap: () => _openInstrument(items[index]),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  void _openInstrument(Map<String, dynamic> instrument) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  instrument['InstrumentName']?.toString() ?? 'Инструмент',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 14),
                _row('Инвентарный номер', instrument['InventoryNumber']),
                _row('Категория', instrument['CategoryName']),
                _row('Производитель', instrument['ManufacturerName']),
                _row('Модель', instrument['ModelName']),
                _row('Цена за день', money(instrument['RentalPricePerDay'])),
                _row('Залог', money(instrument['DepositAmount'])),
                _row('Состояние', instrument['ConditionStatus']),
                _rowWidget('Статус', statusChip(instrument['Status']?.toString())),
                if (instrument['Description'] != null)
                  _row('Описание', instrument['Description']),
                if (widget.isRenter) ...[
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ReservationFormScreen(
                            api: widget.api,
                            instrument: instrument,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.event_available_outlined),
                    label: const Text('Забронировать'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _row(String label, dynamic value) {
    return _rowWidget(label, Text(value?.toString() ?? '—'));
  }

  Widget _rowWidget(String label, Widget value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(label, style: const TextStyle(color: Color(0xFF8A8A8A))),
          ),
          Expanded(child: value),
        ],
      ),
    );
  }
}

class _InstrumentCard extends StatelessWidget {
  const _InstrumentCard({
    required this.instrument,
    required this.isRenter,
    required this.onTap,
  });

  final Map<String, dynamic> instrument;
  final bool isRenter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(3),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Icon(Icons.piano_outlined, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      instrument['InstrumentName']?.toString() ?? 'Инструмент',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${instrument['InventoryNumber'] ?? '—'} · ${instrument['CategoryName'] ?? '—'}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF8A8A8A)),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Text(
                          '${money(instrument['RentalPricePerDay'])}/день',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF4FA9AD),
                            fontSize: 12,
                          ),
                        ),
                        const Spacer(),
                        statusChip(instrument['Status']?.toString()),
                      ],
                    ),
                  ],
                ),
              ),
              if (isRenter) const Icon(Icons.chevron_right, color: Color(0xFF7A7A7A)),
            ],
          ),
        ),
      ),
    );
  }
}
