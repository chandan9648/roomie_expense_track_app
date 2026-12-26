import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/errors.dart';
import '../../core/invite.dart';
import '../../core/types.dart';
import '../../core/validation.dart';
import '../../data/households.dart';
import '../theme.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/primitives.dart';

/// Upper-cases and strips spaces/dashes as the user types.
class _InviteFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = normaliseInviteCode(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.user,
    required this.profile,
    required this.loadError,
    required this.onSignOut,
  });

  final User user;
  final UserProfile? profile;

  /// A failure from the profile listener. Without showing it here, a backend
  /// that cannot be reached looks like a normal "no household yet" screen.
  final String loadError;
  final Future<void> Function() onSignOut;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  String? _busy; // "create" | "join" | "check"
  String _error = '';
  String _nameError = '';
  String _codeError = '';
  String _preview = '';

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(String kind, Future<void> Function() task) async {
    setState(() {
      _busy = kind;
      _error = '';
    });
    try {
      await task();
    } catch (caught) {
      if (mounted) setState(() => _error = describeError(caught));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _create() {
    setState(() => _nameError = '');
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Give your flat a name.');
      return;
    }
    _run('create', () async {
      await createHousehold(widget.user, _name.text);
    });
  }

  void _join() {
    setState(() => _codeError = '');
    if (!isPlausibleInviteCode(_code.text)) {
      setState(() => _codeError = 'Invite codes are 6–10 letters and digits.');
      return;
    }
    _run('join', () async {
      await joinHouseholdByCode(widget.user, _code.text);
    });
  }

  void _check() {
    setState(() {
      _codeError = '';
      _preview = '';
    });
    if (!isPlausibleInviteCode(_code.text)) {
      setState(() => _codeError = 'Invite codes are 6–10 letters and digits.');
      return;
    }
    _run('check', () async {
      final invite = await lookupInvite(_code.text);
                              if (!mounted) return;
      if (invite == null) {
        setState(() => _codeError = 'No household uses that code.');
        return;
      }
      setState(() => _preview = invite.householdName);
    });
  }

  Widget _sectionHead(IconData icon, String title, String subtitle) => Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.indigo50,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: AppColors.indigo600),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15)),
                Text(subtitle,
                    style: const TextStyle(
                        fontSize: 13.5, color: AppColors.slate500)),
              ],
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final rejoinable = (widget.profile?.householdIds ?? const <String>[])
        .where((id) => id.isNotEmpty)
        .toList();

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('ROOMIE EXPENSE TRACK',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1.7,
                                    color: AppColors.indigo600)),
                            const SizedBox(height: 4),
                            const Text('Set up your flat',
                                style: TextStyle(
                                    fontSize: 24, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                              'Signed in as ${widget.user.displayName ?? widget.user.email ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 14, color: AppColors.slate500),
                            ),
                          ],
                        ),
                      ),
                      AppIconButton(
                          icon: Icons.logout,
                          tooltip: 'Sign out',
                          onPressed: () =>
                              confirmSignOut(context, widget.onSignOut)),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (widget.loadError.isNotEmpty && _error.isEmpty) ...[
                    AlertBox(tone: AlertTone.error, message: widget.loadError),
                    const SizedBox(height: 16),
                  ],
                  if (_error.isNotEmpty) ...[
                    AlertBox(
                        tone: AlertTone.error,
                        message: _error,
                        onDismiss: () => setState(() => _error = '')),
                    const SizedBox(height: 16),
                  ],
                  if (rejoinable.isNotEmpty) ...[
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Rejoin a household',
                              style: TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(
                            'You are still a member of ${rejoinable.length == 1 ? 'a household' : 'these households'}.',
                            style: const TextStyle(
                                fontSize: 14, color: AppColors.slate500),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final id in rejoinable)
                                AppButton(
                                  label:
                                      'Open ${id.length > 6 ? id.substring(0, 6) : id}…',
                                  variant: ButtonVariant.secondary,
                                  onPressed: () => _run(
                                      'join',
                                      () =>
                                          switchHousehold(widget.user.uid, id)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ------------------------------------------------ Create
                  AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionHead(Icons.home_outlined, 'Create a household',
                            'You will be its admin.'),
                        const SizedBox(height: 16),
                        FieldBox(
                          label: 'Flat name',
                          error: _nameError,
                          hint: 'Something your roommates will recognise.',
                          child: TextField(
                            controller: _name,
                            maxLength: Limits.householdName,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                                hintText: 'Gomti Nagar Flat', counterText: ''),
                            onChanged: (_) {
                              if (_nameError.isNotEmpty) {
                                setState(() => _nameError = '');
                              }
                            },
                            onSubmitted: (_) => _create(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        AppButton(
                          label: 'Create household',
                          expand: true,
                          loading: _busy == 'create',
                          onPressed: _create,
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      children: [
                        Expanded(child: Divider(color: AppColors.slate200)),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text('OR',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.slate400)),
                        ),
                        Expanded(child: Divider(color: AppColors.slate200)),
                      ],
                    ),
                  ),

                  // -------------------------------------------------- Join
                  AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionHead(
                            Icons.person_add_alt_outlined,
                            'Join with an invite code',
                            'Ask a roommate for the flat code.'),
                        const SizedBox(height: 16),
                        FieldBox(
                          label: 'Invite code',
                          error: _codeError,
                          child: TextField(
                            controller: _code,
                            maxLength: inviteCodeLength + 3,
                            autocorrect: false,
                            enableSuggestions: false,
                            textCapitalization: TextCapitalization.characters,
                            inputFormatters: [_InviteFormatter()],
                            style: const TextStyle(
                                fontFamily: 'monospace',
                                letterSpacing: 3,
                                fontWeight: FontWeight.w600),
                            decoration: const InputDecoration(
                                hintText: 'ABCD-234-XYZ', counterText: ''),
                            onChanged: (_) => setState(() {
                              _codeError = '';
                              _preview = '';
                            }),
                            onSubmitted: (_) => _join(),
                          ),
                        ),
                        if (_preview.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text.rich(TextSpan(
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.emerald700),
                              children: [
                                const TextSpan(text: 'That code opens '),
                                TextSpan(
                                    text: _preview,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                const TextSpan(text: '.'),
                              ],
                            )),
                          ),
                        const SizedBox(height: 16),
                        AppButton(
                          label: 'Check code',
                          icon: Icons.search,
                          variant: ButtonVariant.secondary,
                          expand: true,
                          loading: _busy == 'check',
                          onPressed: _check,
                        ),
                        const SizedBox(height: 8),
                        AppButton(
                          label: 'Join household',
                          expand: true,
                          loading: _busy == 'join',
                          onPressed: _join,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    "An invite code is a credential: anyone who has it can join and see this flat's expenses. Admins can issue a new code at any time, which revokes the old one.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12, color: AppColors.slate500, height: 1.5),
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
