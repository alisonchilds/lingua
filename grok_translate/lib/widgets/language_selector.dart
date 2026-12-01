import 'package:flutter/material.dart';

import '../models/conversation_models.dart';
import '../theme/app_theme.dart';

/// Sleek dark studio dropdown selector for a single language slot.
class LanguageSelector extends StatelessWidget {
  const LanguageSelector({
    super.key,
    required this.label,
    required this.selectedCode,
    required this.onChanged,
    this.enabled = true,
    this.showAuto = true,
  });

  final String label;
  final String selectedCode;
  final ValueChanged<String> onChanged;
  final bool enabled;

  /// When false, the 'Auto Detect' option is excluded from the list.
  final bool showAuto;

  @override
  Widget build(BuildContext context) {
    final languages = showAuto
        ? kSupportedLanguages
        : kSupportedLanguages.where((l) => l.code != 'auto').toList();
    final selected = languages.firstWhere(
      (l) => l.code == selectedCode,
      orElse: () => languages.first,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 10,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: selected.code,
          dropdownColor: AppTheme.surfaceRaised,
          iconEnabledColor: AppTheme.textSecondary,
          style: const TextStyle(
            color: AppTheme.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          ),
          isExpanded: true,
          items: languages
              .map((lang) => DropdownMenuItem(
                    value: lang.code,
                    child: Row(
                      children: [
                        Text(lang.flag, style: const TextStyle(fontSize: 18)),
                        const SizedBox(width: 10),
                        Text(lang.name),
                      ],
                    ),
                  ))
              .toList(),
          onChanged: enabled ? (v) => onChanged(v!) : null,
        ),
      ],
    );
  }
}
