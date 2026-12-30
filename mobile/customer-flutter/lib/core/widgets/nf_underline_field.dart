import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';

/// Input bergaya garis bawah tipis (`underline`) ala `Duet` — bersih tanpa kotak bertumpuk.
class NfUnderlineField extends StatefulWidget {
  const NfUnderlineField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.maxLength,
    this.inputFormatters,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
    this.autofillHints,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;

  @override
  State<NfUnderlineField> createState() => _NfUnderlineFieldState();
}

class _NfUnderlineFieldState extends State<NfUnderlineField> {
  final FocusNode _focus = FocusNode();
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() => _isFocused = _focus.hasFocus);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = isDark ? NfColors.mint : NfColors.forest;
    final idleLine = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final iconColor = _isFocused
        ? activeColor
        : (isDark ? NfColors.mutedDark : NfColors.mutedLight);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!_focus.hasFocus) {
          _focus.requestFocus();
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              AnimatedContainer(
                duration: NfMotion.fast,
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: _isFocused
                      ? activeColor.withValues(alpha: isDark ? 0.16 : 0.10)
                      : (isDark ? Colors.white : NfColors.forest)
                          .withValues(alpha: isDark ? 0.05 : 0.045),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(widget.icon, size: 17, color: iconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  focusNode: _focus,
                  controller: widget.controller,
                  keyboardType: widget.keyboardType,
                  textInputAction: widget.textInputAction,
                  obscureText: widget.obscureText,
                  maxLength: widget.maxLength,
                  inputFormatters: widget.inputFormatters,
                  autofillHints: widget.autofillHints,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  cursorColor: activeColor,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                  decoration: InputDecoration(
                    counterText: '',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    hintText: widget.label,
                    hintStyle: TextStyle(
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      fontWeight: FontWeight.w500,
                      fontSize: 14.5,
                    ),
                  ),
                ),
              ),
              if (widget.suffix != null) widget.suffix!,
            ],
          ),
          AnimatedContainer(
            duration: NfMotion.fast,
            curve: NfMotion.glide,
            height: _isFocused ? 2.0 : 1.0,
            width: double.infinity,
            decoration: BoxDecoration(
              color: _isFocused ? activeColor : idleLine,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}
