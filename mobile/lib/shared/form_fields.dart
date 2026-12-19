import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../app/theme.dart';
import 'format.dart';

/// A tappable row that opens the date picker, with an optional clear button.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.value, required this.onChanged, this.placeholder = 'Optional', this.first, this.last});

  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final String placeholder;
  final DateTime? first;
  final DateTime? last;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: value ?? DateTime.now(),
            firstDate: first ?? DateTime(2000),
            lastDate: last ?? DateTime(2100),
          );
          if (picked != null) onChanged(picked);
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(LucideIcons.calendar, size: 18, color: palette.subtle),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  value == null ? placeholder : formatDate(value!),
                  style: TextStyle(color: value == null ? palette.subtle : palette.foreground),
                ),
              ),
              if (value != null)
                GestureDetector(
                  onTap: () => onChanged(null),
                  child: Icon(LucideIcons.x, size: 18, color: palette.subtle),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A labelled switch row in the surface style used by the forms.
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.label, required this.value, required this.onChanged, this.hint});

  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
                if (hint != null) Text(hint!, style: TextStyle(color: palette.muted, fontSize: 12.5)),
              ],
            ),
          ),
          Switch.adaptive(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// A decimal text field with an optional currency suffix.
InputDecoration moneyDecoration(String? code, {String hint = '0.00'}) => InputDecoration(hintText: hint, suffixText: code);

const decimalKeyboard = TextInputType.numberWithOptions(decimal: true, signed: true);

typedef SheetAction<T> = ({IconData icon, String label, T value, bool destructive});

/// A bottom sheet with a short list of actions. Resolves to the chosen value, or null when dismissed.
Future<T?> showActionSheet<T>(BuildContext context, {required String title, required List<SheetAction<T>> actions}) {
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) {
      final palette = Palette.of(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
          ),
          for (final action in actions)
            ListTile(
              leading: Icon(action.icon, color: action.destructive ? palette.negative : palette.foreground),
              title: Text(action.label, style: TextStyle(color: action.destructive ? palette.negative : palette.foreground)),
              onTap: () => Navigator.pop(context, action.value),
            ),
          const SizedBox(height: 12),
        ],
      );
    },
  );
}
