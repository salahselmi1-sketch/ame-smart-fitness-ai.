import 'package:flutter/material.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';

class SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  final IconData? icon;
  const SectionCard({super.key, required this.title, required this.child, this.trailing, this.icon});
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (icon != null) ...[Icon(icon, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 8)],
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              if (trailing != null) trailing!,
            ]),
            const SizedBox(height: 10),
            child,
          ]),
        ),
      );
}

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color? color;
  const StatTile({super.key, required this.label, required this.value, this.sub, this.color});
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: c.withValues(alpha: 0.10),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: c, fontWeight: FontWeight.bold)),
        if (sub != null) Text(sub!, style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

class StatGrid extends StatelessWidget {
  final List<Widget> children;
  const StatGrid({super.key, required this.children});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        final cols = box.maxWidth > 600 ? 4 : 2;
        final w = (box.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(spacing: 8, runSpacing: 8, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
      });
}

class NumField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? suffix;
  final bool decimal;
  const NumField(this.label, this.controller, {super.key, this.suffix, this.decimal = true});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.numberWithOptions(decimal: decimal, signed: true),
          decoration: InputDecoration(labelText: label, suffixText: suffix),
        ),
      );
}

double? numOf(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

class Disclaimer extends StatelessWidget {
  final String ar, en;
  const Disclaimer({super.key, required this.ar, required this.en});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: AmeColors.amber.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AmeColors.amber.withValues(alpha: 0.5))),
        child: Row(children: [
          const Icon(Icons.info_outline, color: AmeColors.amber, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(t(context, ar, en), style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );
}

Future<bool> confirm(BuildContext context, String msg) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(msg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t(c, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t(c, 'تأكيد', 'Confirm'))),
        ],
      ),
    ) ??
    false;

void toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

Future<String?> promptText(BuildContext context, String title,
    {String initial = '', bool obscure = false, int lines = 1}) async {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, obscureText: obscure, maxLines: obscure ? 1 : lines, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(t(d, 'إلغاء', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(t(d, 'حفظ', 'Save'))),
      ],
    ),
  );
}

String fmt(num? v, [int digits = 0]) => v == null ? '—' : v.toStringAsFixed(digits);

Widget emptyState(BuildContext c, String ar, String en, {IconData icon = Icons.inbox_outlined}) => Padding(
      padding: const EdgeInsets.all(28),
      child: Column(children: [
        Icon(icon, size: 42, color: Theme.of(c).disabledColor),
        const SizedBox(height: 8),
        Text(t(c, ar, en), textAlign: TextAlign.center),
      ]),
    );
