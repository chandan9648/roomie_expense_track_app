import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../core/errors.dart';
import '../../core/invite.dart';
import '../../core/types.dart';
import '../../core/validation.dart';
import '../../data/households.dart';
import '../theme.dart';
import 'confirm_dialog.dart';
import 'primitives.dart';

class HouseholdPanel extends StatefulWidget {
  const HouseholdPanel({
    super.key,
    required this.household,
    required this.members,
    required this.me,
    required this.profile,
    required this.onNotice,
  });

  final Household household;
  final List<Member> members;
  final Member? me;
  final UserProfile? profile;
  final ValueChanged<String> onNotice;

  @override
  State<HouseholdPanel> createState() => _HouseholdPanelState();
}

class _HouseholdPanelState extends State<HouseholdPanel> {
  String _error = '';
  String _busy = '';
  bool _copied = false;
  late final TextEditingController _name =
      TextEditingController(text: widget.household.name);
  Map<String, String> _otherNames = {};
  String _otherIdsKey = '';
  bool _namesLoaded = false;

  bool get _isAdmin => widget.me?.role == MemberRole.admin;

  List<String> get _otherIds =>
      (widget.profile?.householdIds ?? const <String>[])
          .where((id) => id != widget.household.id)
          .toList();

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _loadOtherNames();
  }

  @override
  void didUpdateWidget(covariant HouseholdPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the rename field in step when another admin renames the flat.
    if (oldWidget.household.name != widget.household.name) {
      _name.text = widget.household.name;
    }
    _loadOtherNames();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// A profile snapshot hands back a fresh list every time, so this keys off
  /// the contents rather than the list identity.
  void _loadOtherNames() {
    final key = _otherIds.join(',');
    if (key == _otherIdsKey) return;
    _otherIdsKey = key;
    _namesLoaded = false;
    if (key.isEmpty) {
      setStateSafe(() => _otherNames = {});
      return;
    }
    fetchHouseholdNames(key.split(',')).then((names) {
      if (mounted && _otherIdsKey == key) {
        setState(() {
          _otherNames = names;
          _namesLoaded = true;
        });
      }
    });
  }

  void setStateSafe(VoidCallback fn) {
    if (mounted) {
      // Called during build-phase callbacks too; schedule if needed.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(fn);
      });
    }
  }

  Future<void> _run(String key, Future<void> Function() task) async {
    setState(() {
      _busy = key;
      _error = '';
    });
    try {
      await task();
    } catch (caught) {
      if (mounted) setState(() => _error = describeError(caught));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  /// The confirm-dialog variant of [_run]. It deliberately does not catch:
  /// the dialog shows the failure itself and stays open.
  Future<void> _runConfirmed(String key, Future<void> Function() task) async {
    setState(() {
      _busy = key;
      _error = '';
    });
    try {
      await task();
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _copyCode() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.household.inviteCode));
      if (!mounted) return;
      setState(() => _copied = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() =>
          _error = 'Could not copy automatically. The code is shown above.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final household = widget.household;
    final members = widget.members;
    final me = widget.me;
    final otherIds = _otherIds;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error.isNotEmpty) ...[
          AlertBox(
              tone: AlertTone.error,
              message: _error,
              onDismiss: () => setState(() => _error = '')),
          const SizedBox(height: 20),
        ],

        // ---------------------------------------------------- Invite code
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(
                title: 'Invite code',
                subtitle:
                    'Anyone with this code can join and see your expenses',
                icon: Icons.key_outlined,
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 16),
                      decoration: BoxDecoration(
                        color: AppColors.slate900,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SelectableText(
                        formatInviteCode(household.inviteCode),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 4,
                          fontFeatures: tnum,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      label: _copied ? 'Copied' : 'Copy code',
                      icon: _copied ? Icons.check : Icons.copy_outlined,
                      variant: ButtonVariant.secondary,
                      expand: true,
                      onPressed: _copyCode,
                    ),
                    if (_isAdmin) ...[
                      const SizedBox(height: 8),
                      AppButton(
                        label: 'New code',
                        icon: Icons.refresh,
                        variant: ButtonVariant.secondary,
                        expand: true,
                        loading: _busy == 'rotate',
                        onPressed: () => showConfirmation(
                          context,
                          Confirmation(
                            title: 'Issue a new invite code?',
                            body:
                                'The current code stops working immediately. Anyone you have already shared it with will not be able to join until you send them the new one.',
                            confirmLabel: 'Issue new code',
                            onConfirm: () => _runConfirmed('rotate', () async {
                              if (me == null) return;
                              await rotateInviteCode(household, me.uid);
                              widget.onNotice(
                                  'A new invite code is live. The old one no longer works.');
                            }),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Codes are generated with 10 random characters from a 29-letter alphabet, and Firestore rules allow a lookup only of an exact code — the invite list itself cannot be browsed.',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.slate500, height: 1.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // ------------------------------------------------------ Roommates
        AppCard(
          child: Column(
            children: [
              CardHeader(
                title: 'Roommates',
                subtitle:
                    '${members.length} ${members.length == 1 ? 'member' : 'members'}',
                icon: Icons.group_outlined,
              ),
              for (var i = 0; i < members.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.slate100),
                _memberRow(members[i]),
              ],
            ],
          ),
        ),

        // ------------------------------------------------------ Flat name
        if (_isAdmin) ...[
          const SizedBox(height: 20),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardHeader(title: 'Flat name', icon: Icons.home_outlined),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FieldBox(
                        label: 'Name',
                        child: TextField(
                          controller: _name,
                          maxLength: Limits.householdName,
                          decoration: const InputDecoration(counterText: ''),
                          textInputAction: TextInputAction.done,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AppButton(
                        label: 'Save name',
                        variant: ButtonVariant.secondary,
                        expand: true,
                        loading: _busy == 'rename',
                        onPressed: _name.text.trim() == household.name
                            ? null
                            : () => _run('rename', () async {
                                  await renameHousehold(
                                      household.id, _name.text);
                                  widget.onNotice('Flat name updated.');
                                }),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),

        // ------------------------------------------------ Switch household
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(
                title: 'Switch household',
                subtitle: 'You stay a member of every flat you join',
                icon: Icons.repeat,
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'The dashboard shows one household at a time. Joining another flat with its invite code adds it here and makes it active — it never removes you from this one.',
                      style: TextStyle(
                          fontSize: 14, color: AppColors.slate600, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    if (otherIds.isEmpty)
                      const Text('This is the only household you belong to.',
                          style: TextStyle(
                              fontSize: 14, color: AppColors.slate500))
                    else
                      for (final id in otherIds.where(
                          (id) => !_namesLoaded || _otherNames.containsKey(id)))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AppButton(
                            label: _otherNames[id] ?? 'Loading…',
                            variant: ButtonVariant.secondary,
                            expand: true,
                            loading: _busy == 'switch-$id',
                            onPressed: _otherNames[id] == null
                                ? null
                                : () => _run('switch-$id', () async {
                                      if (me == null) return;
                                      await switchHousehold(me.uid, id);
                                    }),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(_otherNames[id] ?? 'Loading…',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.slate800)),
                                ),
                                if (_busy == 'switch-$id')
                                  const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                else
                                  const Icon(Icons.repeat,
                                      size: 16, color: AppColors.slate600),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // ------------------------------------------------ Leave household
        AppCard(
          borderColor: AppColors.rose200,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(title: 'Leave household', icon: Icons.logout),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      "You will stop seeing this flat's expenses. Your past expenses stay in its history, and you can rejoin later with an invite code.",
                      style: TextStyle(
                          fontSize: 14, color: AppColors.slate600, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      label: 'Leave this household',
                      variant: ButtonVariant.danger,
                      expand: true,
                      loading: _busy == 'leave',
                      onPressed: () => showConfirmation(
                        context,
                        Confirmation(
                          title: 'Leave ${household.name}?',
                          body: household.createdBy == me?.uid &&
                                  members.length > 1 &&
                                  !members.any((m) =>
                                      m.uid != me?.uid &&
                                      m.role == MemberRole.admin)
                              ? 'You created this household. Make another roommate an admin first, so someone can still manage the invite code.'
                              : 'You will lose access to these expenses until you rejoin with an invite code.',
                          confirmLabel: 'Leave household',
                          onConfirm: () => _runConfirmed('leave', () async {
                            if (me == null) return;
                            await leaveHousehold(
                              household,
                              me.uid,
                              members.length,
                              widget.profile?.householdIds ?? const [],
                            );
                            widget.onNotice('You left ${household.name}.');
                          }),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _memberRow(Member member) {
    final household = widget.household;
    final me = widget.me;
    final isMe = member.uid == me?.uid;
    final isCreator = member.uid == household.createdBy;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          Avatar(name: member.displayName, photoURL: member.photoURL),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(member.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (isMe) const Pill('You', tone: BadgeTone.accent),
                    if (member.role == MemberRole.admin) const Pill('Admin'),
                  ],
                ),
                const SizedBox(height: 2),
                // todayISO formats from local date parts, so a late-night join
                // does not display as the following day.
                Text(
                  '${member.email.isEmpty ? 'No email' : member.email} · joined ${formatDateISO(todayISO(DateTime.fromMillisecondsSinceEpoch(member.joinedAt)))}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.slate500),
                ),
              ],
            ),
          ),
          // The creator keeps admin rights so a flat can never be left with
          // nobody able to manage its invite code.
          if (_isAdmin && !isCreator) ...[
            AppIconButton(
              icon: member.role == MemberRole.admin
                  ? Icons.remove_moderator_outlined
                  : Icons.shield_outlined,
              tooltip: member.role == MemberRole.admin
                  ? 'Make ${member.displayName} a member'
                  : 'Make ${member.displayName} an admin',
              size: 36,
              onPressed: _busy == 'role-${member.uid}'
                  ? null
                  : () => _run('role-${member.uid}', () async {
                        final next = member.role == MemberRole.admin
                            ? MemberRole.member
                            : MemberRole.admin;
                        await setMemberRole(household.id, member.uid, next);
                        widget.onNotice(
                            '${member.displayName} is now ${next == MemberRole.admin ? 'an admin' : 'a member'}.');
                      }),
            ),
            if (!isMe)
              AppIconButton(
                icon: Icons.person_remove_outlined,
                tooltip: 'Remove ${member.displayName}',
                size: 36,
                color: AppColors.rose600,
                onPressed: () => showConfirmation(
                  context,
                  Confirmation(
                    title: 'Remove ${member.displayName}?',
                    body:
                        'They lose access to this household immediately. Their past expenses stay in the history but are left out of future splits.',
                    confirmLabel: 'Remove roommate',
                    onConfirm: () =>
                        _runConfirmed('remove-${member.uid}', () async {
                      await removeMember(household.id, member.uid);
                      widget.onNotice('${member.displayName} was removed.');
                    }),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
