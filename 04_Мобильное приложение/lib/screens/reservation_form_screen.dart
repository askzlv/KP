import 'package:flutter/material.dart';

import '../api_client.dart';
import '../utils.dart';

class ReservationFormScreen extends StatefulWidget {
  const ReservationFormScreen({super.key, required this.api, this.instrument});

  final ApiClient api;
  final Map<String, dynamic>? instrument;

  @override
  State<ReservationFormScreen> createState() => _ReservationFormScreenState();
}

class _ReservationFormScreenState extends State<ReservationFormScreen> {
  final _commentController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loadingInstruments = true;
  bool _submitting = false;
  Object? _error;
  List<Map<String, dynamic>> _instruments = [];
  int? _instrumentId;
  DateTimeRange? _range;

  @override
  void initState() {
    super.initState();
    final preselected = widget.instrument?['InstrumentID'];
    _instrumentId = preselected is num ? preselected.toInt() : int.tryParse('$preselected');
    final now = DateTime.now();
    _range = DateTimeRange(
      start: DateTime(now.year, now.month, now.day).add(const Duration(days: 1)),
      end: DateTime(now.year, now.month, now.day).add(const Duration(days: 4)),
    );
    _loadInstruments();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _loadInstruments() async {
    setState(() {
      _loadingInstruments = true;
      _error = null;
    });
    try {
      final data = await widget.api.get('/portal/instruments');
      final raw = data is Map<String, dynamic> ? data['items'] : null;
      _instruments = raw is List
          ? raw.whereType<Map<String, dynamic>>().toList(growable: false)
          : [];
      if (_instrumentId == null && _instruments.isNotEmpty) {
        _instrumentId = _intOf(_instruments.first['InstrumentID']);
      }
    } catch (error) {
      _error = error;
    } finally {
      if (mounted) {
        setState(() => _loadingInstruments = false);
      }
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
      initialDateRange: _range,
      helpText: 'Период бронирования',
      saveText: 'Выбрать',
    );
    if (range != null) {
      setState(() => _range = range);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_instrumentId == null || _range == null) {
      showError(context, 'Выберите инструмент и период.');
      return;
    }
    setState(() => _submitting = true);
    try {
      await widget.api.post('/portal/reservations', {
        'instrument_id': _instrumentId,
        'start_date': isoDate(_range!.start),
        'end_date': isoDate(_range!.end),
        'comment': _commentController.text.trim(),
      });
      if (!mounted) {
        return;
      }
      showInfo(context, 'Заявка на бронирование отправлена.');
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        showError(context, error);
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  int _intOf(dynamic value) {
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse('$value') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новое бронирование')),
      body: _loadingInstruments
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
                        OutlinedButton(onPressed: _loadInstruments, child: const Text('Повторить')),
                      ],
                    ),
                  ),
                )
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      DropdownButtonFormField<int>(
                        initialValue: _instruments.any((item) => _intOf(item['InstrumentID']) == _instrumentId)
                            ? _instrumentId
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Инструмент',
                          prefixIcon: Icon(Icons.piano_outlined),
                        ),
                        items: _instruments
                            .map(
                              (item) => DropdownMenuItem<int>(
                                value: _intOf(item['InstrumentID']),
                                child: Text(
                                  '${item['InstrumentName']} · ${money(item['RentalPricePerDay'])}/день',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(() => _instrumentId = value),
                        validator: (value) => value == null ? 'Выберите инструмент' : null,
                      ),
                      const SizedBox(height: 14),
                      InkWell(
                        borderRadius: BorderRadius.circular(3),
                        onTap: _pickRange,
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Период',
                            prefixIcon: Icon(Icons.date_range_outlined),
                          ),
                          child: Text(
                            _range == null
                                ? 'Выберите даты'
                                : '${formatDate(_range!.start)} — ${formatDate(_range!.end)}',
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _commentController,
                        minLines: 3,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Комментарий',
                          alignLabelWithHint: true,
                          prefixIcon: Icon(Icons.notes_outlined),
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _submitting ? null : _submit,
                        icon: _submitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.send_outlined),
                        label: Text(_submitting ? 'Отправка…' : 'Отправить заявку'),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Менеджер по работе с арендатором подтвердит бронирование.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF8A8A8A), fontSize: 12),
                      ),
                    ],
                  ),
                ),
    );
  }
}
