import 'package:flutter/material.dart';

String money(dynamic value) {
  final number = value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  final rounded = number.round().toString();
  final buffer = StringBuffer();
  for (var index = 0; index < rounded.length; index++) {
    if (index > 0 && (rounded.length - index) % 3 == 0) {
      buffer.write(' ');
    }
    buffer.write(rounded[index]);
  }
  return '${buffer.toString()} ₽';
}

String formatDate(dynamic value) {
  if (value == null) {
    return '—';
  }
  final text = value.toString();
  final parsed = DateTime.tryParse(text);
  if (parsed == null) {
    return text;
  }
  final local = parsed.toLocal();
  return '${local.day.toString().padLeft(2, '0')}.'
      '${local.month.toString().padLeft(2, '0')}.'
      '${local.year}';
}

String formatDateTime(dynamic value) {
  if (value == null) {
    return '—';
  }
  final parsed = DateTime.tryParse(value.toString());
  if (parsed == null) {
    return value.toString();
  }
  final local = parsed.toLocal();
  return '${formatDate(local)} ${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

String isoDate(DateTime date) {
  return '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

Color statusColor(String? status) {
  switch (status) {
    case 'Активна':
    case 'Подтверждена':
    case 'Доступен':
      return const Color(0xFF35A97B);
    case 'Просрочена':
    case 'Требует ремонта':
      return const Color(0xFFFF5A5A);
    case 'Новая':
    case 'На обслуживании':
      return const Color(0xFFF2B84B);
    case 'Отменена':
    case 'Архив':
      return const Color(0xFF8A8A8A);
    default:
      return const Color(0xFF4FA9AD);
  }
}

Widget statusChip(String? status) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: statusColor(status).withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(
      (status ?? '—').toUpperCase(),
      style: TextStyle(
        color: statusColor(status),
        fontWeight: FontWeight.w800,
        fontSize: 10,
        letterSpacing: 0.8,
      ),
    ),
  );
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(error.toString()),
        backgroundColor: const Color(0xFFFF5A5A),
      ),
    );
}

void showInfo(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Widget emptyState(String title, String subtitle) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.inbox_outlined, size: 54, color: Color(0xFF7A7A7A)),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF8A8A8A))),
        ],
      ),
    ),
  );
}
