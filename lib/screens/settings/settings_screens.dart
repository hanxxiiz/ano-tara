import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax/iconsax.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_routes.dart';
import '../../components/atoms/app_avatar.dart';
import '../../components/atoms/app_button.dart';
import '../../components/atoms/app_input_field.dart';
import '../../components/molecules/settings_card.dart';
import '../../components/organisms/app_top_bar.dart';
import '../../components/organisms/delete_account_modal.dart';
import '../../core/constants/app_colors.dart';
import '../../services/account_service.dart';

// Settings, Personal Information, Account and Security, Change Email,
// Change Password, Delete Account and Help & Support (Figma "Settings").
// First version by hanxxiiz; connected to Supabase in task 6.

/// Contact details shown by Help & Support > Contact Support.
const supportPhone = '09420696767';
const supportEmail = 'barathrum_support@gmail.com';

void _message(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Shared page layout: title bar, scrolling content, button pinned low.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.content,
    this.footer,
  });
  final String title;
  final List<Widget> content;
  final Widget? footer;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppTopBar(title: title),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 48),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 72).clamp(0, double.infinity),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...content,
                  if (footer != null) ...[
                    const SizedBox(height: 32),
                    const Spacer(),
                    footer!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _heading(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Text(
    text,
    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
  ),
);

Widget _intro(String title, String subtitle) => Padding(
  padding: const EdgeInsets.only(bottom: 30),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(subtitle, style: const TextStyle(fontSize: 13)),
    ],
  ),
);

Widget _linkCard({
  Key? key,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
  Color color = Colors.white,
  Color textColor = AppColors.secondaryDark,
  bool chevron = true,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 20),
  child: SettingsCard(
    key: key,
    color: color,
    onTap: onTap,
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(subtitle, style: TextStyle(fontSize: 12, color: textColor)),
            ],
          ),
        ),
        if (chevron) Icon(Icons.chevron_right, size: 22, color: textColor),
      ],
    ),
  ),
);

/// Red text under a form for errors from the server (wrong password,
/// username taken, no connection...).
Widget _formError(String? error) => error == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          error,
          key: const ValueKey('form-error'),
          style: const TextStyle(
            color: AppColors.semanticRed,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.service});
  final AccountService? service;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final AccountService _service = widget.service ?? AccountService();
  bool _busy = false;

  Future<void> _logOut() async {
    setState(() => _busy = true);
    await _service.signOut();
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.welcome, (_) => false);
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Settings',
    content: [
      _heading('ACCOUNT'),
      _linkCard(
        key: const ValueKey('settings-personal'),
        title: 'Personal Information',
        subtitle: 'Edit name, username and photo',
        onTap: () =>
            Navigator.pushNamed(context, AppRoutes.personalInformation),
      ),
      _linkCard(
        key: const ValueKey('settings-security'),
        title: 'Account & Security',
        subtitle: 'Email, password and account deletion',
        onTap: () => Navigator.pushNamed(context, AppRoutes.accountSecurity),
      ),
      _linkCard(
        key: const ValueKey('settings-subscription'),
        title: 'Manage Subscription',
        subtitle: 'Plan and billing options',
        onTap: () => Navigator.pushNamed(context, AppRoutes.subscription),
      ),
      const SizedBox(height: 12),
      _heading('GENERAL'),
      const SizedBox(height: 6),
      _linkCard(
        key: const ValueKey('settings-help'),
        title: 'Help & Support',
        subtitle: 'Get help and contact support',
        onTap: () => Navigator.pushNamed(context, AppRoutes.helpSupport),
      ),
    ],
    footer: AppButton(
      key: const ValueKey('settings-logout'),
      text: 'Log Out',
      variant: AppButtonVariant.destructive,
      isLoading: _busy,
      iconTrailing: const Icon(Iconsax.logout, color: Colors.white),
      onPressed: _logOut,
    ),
  );
}

// ---------------------------------------------------------------------------
// Account and Security
// ---------------------------------------------------------------------------

class AccountSecurityScreen extends StatelessWidget {
  const AccountSecurityScreen({super.key, this.service});
  final AccountService? service;

  Future<void> _confirmDelete(BuildContext context) async {
    final accounts = service ?? AccountService();
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DeleteAccountModal(onDelete: accounts.deleteAccount),
    );
    if (deleted == true && context.mounted) {
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.welcome, (_) => false);
      _message(context, 'Your account has been deleted.');
    }
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Account and Security',
    content: [
      _heading('ACCOUNT MANAGEMENT'),
      _linkCard(
        key: const ValueKey('security-email'),
        title: 'Change Email Address',
        subtitle: 'Update your email address.',
        onTap: () => Navigator.pushNamed(context, AppRoutes.changeEmail),
      ),
      _linkCard(
        key: const ValueKey('security-password'),
        title: 'Change Password',
        subtitle: 'Update your account password.',
        onTap: () => Navigator.pushNamed(context, AppRoutes.changePassword),
      ),
      _linkCard(
        key: const ValueKey('security-delete'),
        title: 'Delete Account',
        subtitle: 'Permanently remove your account',
        color: AppColors.primaryOrange,
        textColor: Colors.white,
        chevron: false,
        onTap: () => _confirmDelete(context),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Personal Information
// ---------------------------------------------------------------------------

final _usernamePattern = RegExp(r'^[a-z0-9._]{3,30}$');

String? validateName(String? value, String label) {
  final v = (value ?? '').trim();
  if (v.isEmpty) return 'Enter your $label.';
  if (v.length > 50) return '$label must be 50 characters or fewer.';
  return null;
}

String? validateUsername(String? value) {
  final v = (value ?? '').trim().toLowerCase();
  if (v.isEmpty) return 'Enter a username.';
  if (!_usernamePattern.hasMatch(v)) {
    return 'Use 3–30 letters, numbers, dots or underscores (no spaces).';
  }
  return null;
}

class PersonalInformationScreen extends StatefulWidget {
  const PersonalInformationScreen({super.key, this.service, this.pickPhoto});
  final AccountService? service;

  /// Lets tests supply a photo without opening the gallery.
  final Future<AvatarUpload?> Function()? pickPhoto;

  @override
  State<PersonalInformationScreen> createState() =>
      _PersonalInformationScreenState();
}

class _PersonalInformationScreenState extends State<PersonalInformationScreen> {
  late final AccountService _service = widget.service ?? AccountService();
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _username = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _avatarUrl;
  AvatarUpload? _newPhoto;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final info = await _service.loadPersonalInfo();
      if (!mounted) return;
      _first.text = info.firstName;
      _last.text = info.lastName;
      _username.text = info.username;
      _avatarUrl = info.avatarUrl;
    } catch (e) {
      _error = e is AccountException
          ? e.message
          : "We couldn't load your details. Check your connection.";
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<AvatarUpload?> _pickFromGallery() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 640,
      maxHeight: 640,
      imageQuality: 85,
    );
    if (file == null) return null;
    final ext = file.name.split('.').last.toLowerCase();
    final extension = ext == 'jpeg' ? 'jpg' : ext;
    if (!['jpg', 'png', 'webp'].contains(extension)) {
      throw const AccountException('Choose a JPG, PNG or WEBP photo.');
    }
    return AvatarUpload(bytes: await file.readAsBytes(), extension: extension);
  }

  Future<void> _choosePhoto() async {
    try {
      final photo = await (widget.pickPhoto ?? _pickFromGallery)();
      if (photo != null && mounted) {
        setState(() {
          _newPhoto = photo;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AccountException
              ? e.message
              : "We couldn't open your photos.",
        );
      }
    }
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final info = await _service.savePersonalInfo(
        firstName: _first.text.trim(),
        lastName: _last.text.trim(),
        username: _username.text.trim(),
        photo: _newPhoto,
      );
      if (!mounted) return;
      setState(() {
        _avatarUrl = info.avatarUrl;
        _newPhoto = null;
      });
      _message(context, 'Your changes were saved.');
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AccountException
              ? e.message
              : "We couldn't save your changes. Please try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _avatar() {
    final photo = _newPhoto;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (photo != null)
          Container(
            width: 106,
            height: 106,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.secondaryDark, width: 2),
              image: DecorationImage(
                image: MemoryImage(photo.bytes),
                fit: BoxFit.cover,
              ),
            ),
          )
        else
          AppAvatar(
            size: 106,
            imageUrl: _avatarUrl,
            hasBorder: true,
            backgroundColor: AppColors.secondaryLight,
          ),
        Positioned(
          right: -6,
          bottom: -6,
          child: IconButton.filled(
            key: const ValueKey('edit-photo'),
            onPressed: _busy || _loading ? null : _choosePhoto,
            tooltip: 'Change profile photo',
            style: IconButton.styleFrom(
              backgroundColor: AppColors.primaryNavy,
              side: const BorderSide(color: AppColors.secondaryDark, width: 2),
            ),
            icon: const Icon(Iconsax.edit_25, size: 18, color: Colors.white),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Personal Information',
    content: [
      _intro(
        'Edit Personal Information',
        'Update your name, username, and profile photo.',
      ),
      if (_loading)
        const Center(child: CircularProgressIndicator())
      else ...[
        Center(child: _avatar()),
        const SizedBox(height: 30),
        Form(
          key: _form,
          child: Column(
            children: [
              AppInputField(
                key: const ValueKey('first-name'),
                label: 'First Name',
                controller: _first,
                isEnabled: !_busy,
                validator: (v) => validateName(v, 'first name'),
              ),
              const SizedBox(height: 22),
              AppInputField(
                key: const ValueKey('last-name'),
                label: 'Last Name',
                controller: _last,
                isEnabled: !_busy,
                validator: (v) => validateName(v, 'last name'),
              ),
              const SizedBox(height: 22),
              AppInputField(
                key: const ValueKey('username'),
                label: 'Username',
                controller: _username,
                isEnabled: !_busy,
                validator: validateUsername,
              ),
            ],
          ),
        ),
        _formError(_error),
      ],
    ],
    footer: AppButton(
      key: const ValueKey('save-changes'),
      text: 'Save Changes',
      isLoading: _busy,
      isDisabled: _loading,
      onPressed: _save,
    ),
  );
}

// ---------------------------------------------------------------------------
// Change Email
// ---------------------------------------------------------------------------

final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

class ChangeEmailScreen extends StatefulWidget {
  const ChangeEmailScreen({super.key, this.service});
  final AccountService? service;
  @override
  State<ChangeEmailScreen> createState() => _ChangeEmailScreenState();
}

class _ChangeEmailScreenState extends State<ChangeEmailScreen> {
  late final AccountService _service = widget.service ?? AccountService();
  final _form = GlobalKey<FormState>();
  late final _current = TextEditingController(text: _service.currentEmail);
  final _new = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _sentTo;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final email = _new.text.trim();
    setState(() => _busy = true);
    try {
      await _service.changeEmail(email);
      if (mounted) setState(() => _sentTo = email);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AccountException
              ? e.message
              : "We couldn't change your email. Please try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Account and Security',
    content: [
      _intro(
        'Edit Email Address',
        'Update your email address and confirm the new one.',
      ),
      Form(
        key: _form,
        child: Column(
          children: [
            AppInputField(
              key: const ValueKey('current-email'),
              label: 'Current Email',
              controller: _current,
              isReadOnly: true,
            ),
            const SizedBox(height: 22),
            AppInputField(
              key: const ValueKey('new-email'),
              label: 'New Email',
              hint: 'newemail@example.com',
              controller: _new,
              isEnabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              validator: (value) {
                final v = (value ?? '').trim();
                if (v.isEmpty) return 'Enter your new email address.';
                if (!_emailPattern.hasMatch(v)) {
                  return 'Enter a valid email address, like name@example.com.';
                }
                if (v.toLowerCase() == _current.text.trim().toLowerCase()) {
                  return 'This is already your email. Enter a different one.';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      _formError(_error),
      if (_sentTo != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'We sent a confirmation link to $_sentTo. Your email changes '
            'after you open that link.',
            key: const ValueKey('email-sent'),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
    ],
    footer: AppButton(
      key: const ValueKey('save-changes'),
      text: 'Save Changes',
      isLoading: _busy,
      onPressed: _save,
    ),
  );
}

// ---------------------------------------------------------------------------
// Change Password
// ---------------------------------------------------------------------------

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, this.service});
  final AccountService? service;
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  late final AccountService _service = widget.service ?? AccountService();
  final _form = GlobalKey<FormState>();
  final _fields = List.generate(3, (_) => TextEditingController());
  final _visible = [false, false, false];
  bool _busy = false;
  String? _error;

  static const _labels = [
    'Current Password',
    'New Password',
    'Confirm New Password',
  ];
  static const _keys = ['current-password', 'new-password', 'confirm-password'];

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  String? _validate(int i, String? value) {
    final v = value ?? '';
    if (v.isEmpty) {
      return i == 0
          ? 'Enter your current password.'
          : i == 1
          ? 'Enter a new password.'
          : 'Type your new password again.';
    }
    if (i == 1) {
      if (v.length < 8) return 'Use at least 8 characters.';
      if (v == _fields[0].text) {
        return 'Your new password must be different from the current one.';
      }
    }
    if (i == 2 && v != _fields[1].text) return 'Passwords do not match.';
    return null;
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await _service.changePassword(
        currentPassword: _fields[0].text,
        newPassword: _fields[1].text,
      );
      if (!mounted) return;
      for (final f in _fields) {
        f.clear();
      }
      _message(context, 'Your password was changed.');
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AccountException
              ? e.message
              : "We couldn't change your password. Please try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Account and Security',
    content: [
      _intro(
        'Change Password',
        'Enter your current password and choose a new one.',
      ),
      Form(
        key: _form,
        child: Column(
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: AppInputField(
                  key: ValueKey(_keys[i]),
                  label: _labels[i],
                  controller: _fields[i],
                  isEnabled: !_busy,
                  isPassword: !_visible[i],
                  suffixIcon: IconButton(
                    key: ValueKey('${_keys[i]}-toggle'),
                    tooltip: _visible[i] ? 'Hide password' : 'Show password',
                    onPressed: () => setState(() => _visible[i] = !_visible[i]),
                    icon: Icon(_visible[i] ? Iconsax.eye : Iconsax.eye_slash),
                  ),
                  validator: (v) => _validate(i, v),
                ),
              ),
          ],
        ),
      ),
      _formError(_error),
    ],
    footer: AppButton(
      key: const ValueKey('save-changes'),
      text: 'Save Changes',
      isLoading: _busy,
      onPressed: _save,
    ),
  );
}

// ---------------------------------------------------------------------------
// Help & Support
// ---------------------------------------------------------------------------

class HelpSupportScreen extends StatefulWidget {
  const HelpSupportScreen({super.key});
  @override
  State<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpSupportScreenState extends State<HelpSupportScreen> {
  int? _expanded = 0;
  static const _questions = [
    'How do I reset my password?',
    'Why is my payment still pending?',
    'How do I upgrade my subscription?',
    'How do I add members to my group?',
  ];
  static const _answers = [
    'Go to Settings → Account & Security → Change Password, then follow the instructions to update it.',
    'Payment confirmation may take time. Keep the QR screen open and tap "Check status". If the QR expires, your plan is not changed and you can generate a new QR.',
    'Go to Settings → Manage Subscription → View upgrade plans, then choose Trip Pass or Plus. Only group organizers can buy a plan.',
    'Open your group and use its invite option to share the group code or invite new members.',
  ];

  Future<void> _contact(Uri uri, String copyText) async {
    var opened = false;
    try {
      opened = await launchUrl(uri);
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: copyText));
      if (mounted) _message(context, 'Copied $copyText');
    }
  }

  void _showContact() => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.secondaryDark, width: 2),
      ),
      title: const Text('Contact Support'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Our team will get back to you as soon as possible.'),
          const SizedBox(height: 12),
          ListTile(
            key: const ValueKey('support-phone'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Iconsax.call, color: AppColors.primaryNavy),
            title: const Text(supportPhone),
            subtitle: const Text('Call or text us'),
            onTap: () =>
                _contact(Uri(scheme: 'tel', path: supportPhone), supportPhone),
          ),
          ListTile(
            key: const ValueKey('support-email'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Iconsax.sms, color: AppColors.primaryNavy),
            title: const Text(supportEmail),
            subtitle: const Text('Email us'),
            onTap: () => _contact(
              Uri(
                scheme: 'mailto',
                path: supportEmail,
                query: 'subject=Ano Tara support',
              ),
              supportEmail,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Help & Support',
    content: [
      _intro('How can we help?', 'Tap a question to view the answer.'),
      _heading('FREQUENTLY ASKED QUESTIONS'),
      ...List.generate(
        _questions.length,
        (i) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: SettingsCard(
            onTap: () => setState(() => _expanded = _expanded == i ? null : i),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _questions[i],
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Icon(
                      _expanded == i
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                    ),
                  ],
                ),
                if (_expanded == i) ...[
                  const Divider(height: 28),
                  Text(
                    _answers[i],
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.carla,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
      SettingsCard(
        color: const Color(0xFFE8F2F9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Still need a hand?',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Have a question we missed? Reach out to our team.',
              style: TextStyle(fontSize: 13),
            ),
            const Divider(height: 28),
            AppButton(
              key: const ValueKey('contact-support'),
              text: 'Contact Support',
              size: AppButtonSize.small,
              onPressed: _showContact,
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ],
  );
}
