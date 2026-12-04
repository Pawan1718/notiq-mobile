import 'package:flutter/material.dart';

/// Semantic tones follow the Web status vocabulary without changing status data.
class NotiqStatusChip extends StatelessWidget {
  const NotiqStatusChip({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    final value = label.toLowerCase();
    final warning = value.contains('pending') || (value.contains('complete') && value.contains('fail'));
    final error = !warning && (value.contains('fail') || value.contains('cancel'));
    final success = !warning && !error && (value.contains('complete') || value.contains('deliver') || value.contains('sent') || value.contains('resolved'));
    final tone = warning ? (dark ? const Color(0xFFFCD34D) : const Color(0xFF92400E))
        : error ? s.error
        : success ? (dark ? const Color(0xFF86EFAC) : const Color(0xFF166534))
        : s.onSurfaceVariant;
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: tone.withValues(alpha: .12), borderRadius: BorderRadius.circular(100)),
      child: Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: tone, fontWeight: FontWeight.w600)));
  }
}
