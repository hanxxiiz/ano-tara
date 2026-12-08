import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../services/account_service.dart';
import '../atoms/app_button.dart';
import '../atoms/app_input_field.dart';
import 'app_modal_bottom_sheet.dart';

/// Password confirmation UI. The caller supplies the secure deletion operation.
class DeleteAccountModal extends StatefulWidget {
  const DeleteAccountModal({super.key, required this.onDelete});

  final Future<void> Function(String password) onDelete;

  static Future<bool?> show(
    BuildContext context, {
    required Future<void> Function(String password) onDelete,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => DeleteAccountModal(onDelete: onDelete),
    );
  }

  @override
  State<DeleteAccountModal> createState() => _DeleteAccountModalState();
}

class _DeleteAccountModalState extends State<DeleteAccountModal> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password to continue.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDelete(_password.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AccountException
              ? e.message
              : 'Unable to delete your account. Please try again or contact support.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
      canPop: !_busy,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: AppBottomSheetSurface(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: AppModalCloseButton(
                    key: const ValueKey('delete-account-close'),
                    onTap: _busy ? null : () => Navigator.pop(context),
                  ),
                ),
                const AppWarningHexagonBadge(),
                const SizedBox(height: 16),
                Text(
                  'Delete your account?',
                  style: AppTypography.h2.copyWith(
                    color: AppColors.secondaryDark,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'This action is permanent. Your account and its associated data will be deleted.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.carla,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                AppInputField(
                  key: const ValueKey('delete-password'),
                  label: 'CONFIRM YOUR PASSWORD',
                  hint: 'Enter your password',
                  controller: _password,
                  isPassword: true,
                  isEnabled: !_busy,
                  errorText: _error,
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        key: const ValueKey('delete-cancel'),
                        text: 'Cancel',
                        variant: AppButtonVariant.secondary,
                        customHeight: 50,
                        borderRadius: 16,
                        onPressed: _busy
                            ? null
                            : () => Navigator.pop(context, false),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppButton(
                        key: const ValueKey('delete-confirm'),
                        text: 'Delete Account',
                        variant: AppButtonVariant.destructive,
                        customHeight: 50,
                        borderRadius: 16,
                        isLoading: _busy,
                        onPressed: _delete,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
