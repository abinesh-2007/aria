import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_motion.dart';
import '../../core/theme/aria_theme_extensions.dart';

/// Reusable Material 3 text field styled with ARIA Living Intelligence crisp
/// 1px luminous hairline borders and smooth [AriaFocusGlow] focus transitions.
class AppTextField extends StatelessWidget {
  final TextEditingController? controller;
  final String? hintText;
  final String? labelText;
  final String? helperText;
  final String? errorText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int? maxLines;
  final int? minLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;

  const AppTextField({
    super.key,
    this.controller,
    this.hintText,
    this.labelText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.minLines,
    this.keyboardType,
    this.textInputAction,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hasError = errorText != null && errorText!.isNotEmpty;

    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      obscureText: obscureText,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      maxLines: maxLines,
      minLines: minLines,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofocus: autofocus,
      enabled: enabled,
      style: theme.textTheme.bodyMedium?.copyWith(
        leadingDistribution: TextLeadingDistribution.even,
      ),
      decoration: InputDecoration(
        labelText: labelText,
        hintText: hintText,
        helperText: helperText,
        errorText: errorText,
        hintStyle: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant.withValues(alpha: 0.72),
        ),
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: isDark ? colors.surfaceContainerLow : colors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: tokens.subtleBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: colors.error, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: colors.error, width: 1.6),
        ),
      ),
    );

    if (!enabled) return field;

    return AriaFocusGlow(
      focusNode: focusNode,
      hasError: hasError,
      borderRadius: AriaRadius.input,
      drawBorder: false,
      glowBlurRadius: (helperText == null && !hasError) ? 16.0 : 10.0,
      child: field,
    );
  }
}
