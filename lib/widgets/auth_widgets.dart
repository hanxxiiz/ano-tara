import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:iconsax/iconsax.dart';

import '../theme/app_theme.dart';

/// Hard drop shadow used on buttons and code boxes in the design.
const _hardShadow = [BoxShadow(color: AppColors.ink, offset: Offset(0, 4))];

/// Page shell for the auth screens: back arrow on top, scrollable body below.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.children,
    this.showBack = true,
    this.onBack,
  });

  final List<Widget> children;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (showBack)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, top: 4),
                  child: IconButton(
                    onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back, color: AppColors.ink),
                  ),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(17, 8, 17, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Brand logo, or an icon badge on password recovery screens.
class LogoBadge extends StatelessWidget {
  const LogoBadge({super.key, this.size = 98, this.icon});

  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (icon == null) {
      return Center(
        child: Image.asset('assets/icons/logo.png', width: size, height: size),
      );
    }
    return Center(
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          color: AppColors.accent,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: size * 0.45),
      ),
    );
  }
}

class AuthHeader extends StatelessWidget {
  const AuthHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: Colors.black,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 18),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              color: Colors.black,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

enum AppButtonVariant { primary, secondary }

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.icon,
    this.leading,
    this.height = 60,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final IconData? icon;

  /// Custom leading widget (e.g. a brand logo). Takes precedence over [icon].
  final Widget? leading;
  final double height;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final isPrimary = variant == AppButtonVariant.primary;
    final background = isPrimary ? AppColors.navy : AppColors.field;
    final foreground = isPrimary ? Colors.white : AppColors.ink;
    final radius = BorderRadius.circular(16);

    return Container(
      height: height,
      decoration: BoxDecoration(borderRadius: radius, boxShadow: _hardShadow),
      child: Material(
        color: background,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(color: AppColors.ink, width: 2),
        ),
        child: InkWell(
          onTap: loading ? null : onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: loading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (leading != null) ...[
                          leading!,
                          const SizedBox(width: 12),
                        ] else if (icon != null) ...[
                          Icon(icon, color: foreground, size: 24),
                          const SizedBox(width: 12),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: foreground,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.label,
    this.controller,
    this.keyboardType,
    this.obscureText = false,
    this.validator,
    this.textInputAction = TextInputAction.next,
    this.autofillHints,
    this.prefixText,
  });

  final String label;
  final TextEditingController? controller;
  final TextInputType? keyboardType;
  final bool obscureText;
  final FormFieldValidator<String>? validator;
  final TextInputAction textInputAction;
  final Iterable<String>? autofillHints;

  /// Fixed text shown before the input (e.g. "@" for usernames). It is not
  /// part of the value and is drawn lighter than the typed text.
  final String? prefixText;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _obscured = widget.obscureText;
  bool _focused = false;

  static const _inputStyle = TextStyle(fontSize: 14, color: AppColors.ink);

  OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: BorderSide(color: color, width: 2),
  );

  @override
  Widget build(BuildContext context) {
    final prefix = widget.prefixText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // Indented so the label lines up with the text inside the field.
          padding: const EdgeInsets.only(left: 6),
          child: Text(
            widget.label,
            // Matches the border color, so the active field reads as one.
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: _focused ? AppColors.navy : AppColors.ink,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Focus(
          onFocusChange: (f) => setState(() => _focused = f),
          child: TextFormField(
            controller: widget.controller,
            keyboardType: widget.keyboardType,
            obscureText: _obscured,
            // Larger dot than the default bullet so hidden characters read
            // clearly.
            obscuringCharacter: '●',
            validator: widget.validator,
            textInputAction: widget.textInputAction,
            autofillHints: widget.autofillHints,
            style: _obscured
                ? _inputStyle.copyWith(letterSpacing: 2)
                : _inputStyle,
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.field,
              contentPadding: EdgeInsets.fromLTRB(
                prefix == null ? 16 : 0,
                16,
                16,
                16,
              ),
              border: _border(AppColors.ink),
              enabledBorder: _border(AppColors.ink),
              focusedBorder: _border(AppColors.navy),
              errorBorder: _border(AppColors.accent),
              focusedErrorBorder: _border(AppColors.accent),
              // A prefix icon stays visible even when the field is empty and
              // unfocused, unlike InputDecoration.prefixText.
              prefixIcon: prefix == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(left: 16, right: 1),
                      child: Text(
                        prefix,
                        style: _inputStyle.copyWith(
                          color: AppColors.ink.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
              prefixIconConstraints: const BoxConstraints(),
              suffixIcon: widget.obscureText
                  ? Semantics(
                      button: true,
                      label: _obscured ? 'Show password' : 'Hide password',
                      // Plain toggle: no ripple or press animation.
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _obscured = !_obscured),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Icon(
                            _obscured ? Iconsax.eye_slash : Iconsax.eye,
                            color: AppColors.ink,
                            size: 22,
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Google's "G" mark drawn flat in a single color.
class GoogleMonoIcon extends StatelessWidget {
  const GoogleMonoIcon({super.key, this.size = 20, this.color = AppColors.ink});

  final double size;
  final Color color;

  static const _svg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
      '<path d="M12.48 10.92v3.28h7.84c-.24 1.84-.853 3.187-1.787 4.133-1.147 '
      '1.147-2.933 2.4-6.053 2.4-4.827 0-8.6-3.893-8.6-8.72s3.773-8.72 8.6-8.72'
      'c2.6 0 4.507 1.027 5.907 2.347l2.307-2.307C18.747 1.44 16.133 0 12.48 0 '
      '5.867 0 .307 5.387.307 12s5.56 12 12.173 12c3.573 0 6.267-1.173 '
      '8.373-3.36 2.16-2.16 2.84-5.213 2.84-7.667 0-.76-.053-1.467-.173-2.053'
      'H12.48z"/></svg>';

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      _svg,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      semanticsLabel: 'Google',
    );
  }
}

/// "Don't have an account? Sign Up" style line with a tappable orange action.
class FooterPrompt extends StatelessWidget {
  const FooterPrompt({
    super.key,
    required this.prompt,
    required this.action,
    required this.onTap,
  });

  final String prompt;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '$prompt ',
          style: const TextStyle(fontSize: 14, color: Colors.black),
        ),
        GestureDetector(
          onTap: onTap,
          child: Text(
            action,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.accent,
            ),
          ),
        ),
      ],
    );
  }
}

/// Row of single-digit boxes for the verification code. Supports paste.
class OtpInput extends StatefulWidget {
  const OtpInput({super.key, this.length = 6, required this.onChanged});

  final int length;
  final ValueChanged<String> onChanged;

  @override
  State<OtpInput> createState() => _OtpInputState();
}

class _OtpInputState extends State<OtpInput> {
  late final _controllers = List.generate(
    widget.length,
    (_) => TextEditingController(),
  );
  late final _nodes = List.generate(widget.length, (_) => FocusNode());

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _onChanged(int index, String value) {
    if (value.length >= widget.length) {
      // Pasted a full code: spread it across the boxes.
      for (var i = 0; i < widget.length; i++) {
        _controllers[i].text = value[i];
      }
      _nodes.last.requestFocus();
    } else if (value.length > 1) {
      // Typed into a filled box: keep the newest digit and move on.
      _controllers[index].text = value.characters.last;
      if (index < widget.length - 1) _nodes[index + 1].requestFocus();
    } else if (value.isNotEmpty && index < widget.length - 1) {
      _nodes[index + 1].requestFocus();
    } else if (value.isEmpty && index > 0) {
      _nodes[index - 1].requestFocus();
    }
    widget.onChanged(_controllers.map((c) => c.text).join());
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < widget.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.field,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.ink, width: 2),
                boxShadow: _hardShadow,
              ),
              child: TextField(
                controller: _controllers[i],
                focusNode: _nodes[i],
                textAlign: TextAlign.center,
                textAlignVertical: TextAlignVertical.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
                decoration: const InputDecoration(
                  isCollapsed: true,
                  hintText: '',
                  counterText: '',
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                ),
                onChanged: (value) => _onChanged(i, value),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
