import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/branding.dart';
import '../../core/dates.dart';
import '../../core/invite.dart';
import '../../core/money.dart';
import '../../core/reports.dart';
import '../../core/settlements.dart';
import '../../core/types.dart';
import '../../data/households.dart';
import '../../state/household_controller.dart';
import '../../state/notification_controller.dart';
import '../ads/banner_ad_slot.dart';
import '../theme.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/activity_panel.dart';
import '../widgets/app_exit_guard.dart';
import '../widgets/expense_form_sheet.dart';
import '../widgets/expense_list.dart';
import '../widgets/export_sheet.dart';
import '../widgets/household_panel.dart';
import '../widgets/member_balances.dart';
import '../widgets/month_picker.dart';
import '../widgets/notification_settings.dart';
import '../widgets/primitives.dart';
import '../widgets/settlement_panel.dart';
import '../widgets/settlement_cycle_sheet.dart';
import '../widgets/settlement_history_panel.dart';
import '../widgets/spend_filter.dart';
import '../widgets/summary_cards.dart';
import 'simple_screens.dart';

const int _recentCount = 5;

enum DashTab { overview, expenses, settle, flat, activity }

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.user,
    required this.state,
    required this.household,
    required this.onSignOut,
    this.notificationRequest = 0,
    this.notificationTab,
  });

  final User user;
  final HouseholdController state;
  final Household household;
  final Future<void> Function() onSignOut;
  final int notificationRequest;
  final DashTab? notificationTab;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DashTab _tab = DashTab.overview;
  String _month = currentMonthKey();
  String _payer = allPayers;
  String _notice = '';
  String _error = '';
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.notificationTab ?? DashTab.overview;
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.notificationRequest != oldWidget.notificationRequest &&
        widget.notificationTab != null) {
      _tab = widget.notificationTab!;
    }
  }

  void _setNotice(String message) {
    if (mounted) setState(() => _notice = message);
  }

  Future<void> _copyCode() async {
    final code = widget.household.inviteCode;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (!mounted) return;
      setState(() => _copied = true);
      _setNotice('Invite code copied. Share it only with your roommates.');
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    } catch (_) {
      _setNotice('Copy failed. The code is ${formatInviteCode(code)}.');
    }
  }

  void _openForm(Expense? expense) {
    showExpenseForm(
      context,
      householdId: widget.household.id,
      actor: widget.user,
      expense: expense,
      members: widget.state.members,
      currentUid: widget.user.uid,
      currentRole: widget.state.me?.role,
      onSaved: _setNotice,
    );
  }

  void _confirmDelete(Expense expense) {
    showConfirmation(
      context,
      Confirmation(
        title: 'Delete this expense?',
        body:
            '"${expense.description}" for ${formatPaise(expense.amountPaise)} will be removed for everyone. This cannot be undone.',
        confirmLabel: 'Delete expense',
        onConfirm: () async {
          setState(() => _error = '');
          await removeExpense(widget.household.id, expense, widget.user);
          _setNotice('Expense deleted.');
        },
      ),
    );
  }

  Future<void> _startSettlementCycle() async {
    final expenses = widget.state.expenses;
    DateRange defaultRange;
    if (_month != allTime) {
      defaultRange = monthRange(_month);
    } else if (expenses.isNotEmpty) {
      final dates = expenses.map((e) => e.date).toList()..sort();
      defaultRange = DateRange(dates.first, dates.last);
    } else {
      defaultRange = monthRange(currentMonthKey());
    }

    final range = await showSettlementCycleSheet(
      context,
      initialRange: defaultRange,
    );
    if (range == null || !mounted) return;

    final selected = expenses
        .where((e) =>
            e.date.compareTo(range.startISO) >= 0 &&
            e.date.compareTo(range.endISO) <= 0)
        .toList();
    if (selected.isEmpty) {
      _setNotice(
          'There are no expenses in that date range. Choose dates that include expenses.');
      return;
    }
    final total = totalPaise(selected);
    await showConfirmation(
      context,
      Confirmation(
        title: 'Start a new settlement cycle?',
        body:
            '${selected.length} ${selected.length == 1 ? 'expense' : 'expenses'} totaling ${formatPaise(total)} from ${formatDateISO(range.startISO)} to ${formatDateISO(range.endISO)} will be saved in settlement history and removed from the active expense list.',
        confirmLabel: 'Settle and start cycle',
        onConfirm: () async {
          await startSettlementCycle(
            householdId: widget.household.id,
            startDate: range.startISO,
            endDate: range.endISO,
            actor: widget.user,
          );
          if (mounted) {
            setState(() {
              _month = currentMonthKey();
              _payer = allPayers;
            });
            _setNotice(
                'Settlement cycle saved. The selected expenses are in history.');
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final household = widget.household;
    final members = state.members;
    final expenses = state.expenses;
    final me = state.me;
    final user = widget.user;

    final months = monthsWithData(expenses.map((e) => e.date));
    final visible =
        expenses.where((e) => matchesMonth(e.date, _month)).toList();

    // The settlement is derived purely from the selected month, which is what
    // makes month-end accounting work without ever deleting history.
    final settlement = calculateSettlement(
      [
        for (final m in members)
          SettlementMember(uid: m.uid, name: m.displayName)
      ],
      [
        for (final e in visible)
          SettlementExpense(paidBy: e.paidBy, amountPaise: e.amountPaise)
      ],
    );

    Balance? mine;
    for (final b in settlement.balances) {
      if (b.uid == user.uid) mine = b;
    }

    // "Who spent what" for the selected month.
    final breakdown = spendByPayer(visible, members);

    // A former roommate can be chosen in one month and have no history in the
    // next — fall back to everyone rather than show a blank control.
    final selectedPayer =
        _payer != allPayers && !breakdown.any((p) => p.uid == _payer)
            ? allPayers
            : _payer;

    final listed =
        visible.where((e) => matchesPayer(e, selectedPayer)).toList();

    /// What the export sheet opens on: the month on screen, or all history.
    DateRange exportRange() {
      if (_month != allTime) return monthRange(_month);
      final dates = expenses
          .map((e) => e.date)
          .where((d) => d.isNotEmpty)
          .toList()
        ..sort();
      final today = todayISO();
      final latest = dates.isEmpty ? null : dates.last;
      return DateRange(
        dates.isEmpty ? monthRange(currentMonthKey()).startISO : dates.first,
        // A purchase dated ahead of today still belongs in the range.
        latest != null && latest.compareTo(today) > 0 ? latest : today,
      );
    }

    final monthLabel = formatMonthKey(_month);
    final periodSubtitle =
        _month == allTime ? 'Every expense ever logged' : '$monthLabel only';
    final firstName = (user.displayName ?? 'roomie').split(' ').first;

    Widget body;
    switch (_tab) {
      case DashTab.overview:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SummaryCards(
              totalPaise: settlement.totalPaise,
              memberCount: settlement.memberCount,
              month: _month,
              mine: mine,
            ),
            const SizedBox(height: 20),
            MemberBalances(
              balances: settlement.balances,
              members: members,
              totalPaise: settlement.totalPaise,
              currentUid: user.uid,
            ),
            const SizedBox(height: 20),
            ExpenseList(
              title: 'Recent expenses',
              subtitle: periodSubtitle,
              expenses: visible.take(_recentCount).toList(),
              members: members,
              currentUid: user.uid,
              currentRole: me?.role,
              loading: state.expensesLoading,
              onEdit: _openForm,
              onDelete: _confirmDelete,
              action: visible.length > _recentCount
                  ? TextButton(
                      onPressed: () => setState(() => _tab = DashTab.expenses),
                      child: const Text('View all',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                    )
                  : null,
            ),
          ],
        );
      case DashTab.expenses:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppCard(
              padding: const EdgeInsets.all(16),
              child: SpendFilter(
                value: selectedPayer,
                onChanged: (v) => setState(() => _payer = v),
                breakdown: breakdown,
                totalPaise: totalPaise(visible),
                entryCount: visible.length,
                periodLabel:
                    _month == allTime ? 'all spending' : '$monthLabel spending',
                onExport: () => showExportSheet(
                  context,
                  expenses: expenses,
                  members: members,
                  householdName: household.name,
                  defaultRange: exportRange(),
                  defaultPayer: selectedPayer,
                  onDownloaded: _setNotice,
                ),
              ),
            ),
            const SizedBox(height: 16),
            ExpenseList(
              title: 'Expenses · $monthLabel',
              subtitle:
                  '${listed.length} ${listed.length == 1 ? 'entry' : 'entries'} · ${formatPaise(totalPaise(listed))}',
              expenses: listed,
              members: members,
              currentUid: user.uid,
              currentRole: me?.role,
              loading: state.expensesLoading,
              onEdit: _openForm,
              onDelete: _confirmDelete,
              action: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: AppButton(
                    label: 'Add',
                    icon: Icons.add,
                    onPressed: () => _openForm(null)),
              ),
              emptyDescription: selectedPayer != allPayers
                  ? 'Nothing was logged by this roommate in $monthLabel.'
                  : _month == allTime
                      ? 'No expenses have been logged in this household yet.'
                      : 'Nothing was logged in $monthLabel. Pick another month or add a purchase.',
            ),
          ],
        );
      case DashTab.settle:
        body = Column(
          children: [
            if (members.isEmpty)
              const AppCard(
                child: Column(
                  children: [
                    CardHeader(title: 'Settlement'),
                    EmptyState(
                      icon: Icons.add,
                      title: 'No members yet',
                      description:
                          'Share your invite code so roommates can join and split expenses.',
                    ),
                  ],
                ),
              )
            else
              SettlementPanel(
                  settlement: settlement, month: _month, currentUid: user.uid),
            const SizedBox(height: 20),
            SettlementHistoryPanel(
              records: state.settlementRecords,
              loading: state.settlementRecordsLoading,
              error: state.settlementRecordsError,
              onStartCycle:
                  me?.role == MemberRole.admin ? _startSettlementCycle : null,
            ),
          ],
        );
      case DashTab.flat:
        body = HouseholdPanel(
          household: household,
          members: members,
          me: me,
          profile: state.profile,
          onNotice: _setNotice,
        );
      case DashTab.activity:
        body = ActivityPanel(
          logs: state.activityLogs,
          loading: state.activityLogsLoading,
          error: state.activityLogsError,
        );
    }

    return AppExitGuard(
      onInternalBack: _tab == DashTab.overview
          ? null
          : () => setState(() => _tab = DashTab.overview),
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Row(
            children: [
              const LogoMark(size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(household.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    const Text('$appName · live',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 12, color: AppColors.slate500)),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (NotificationController.supported)
              AppIconButton(
                icon: Icons.notifications_outlined,
                tooltip: 'Notification settings',
                onPressed: () => showNotificationSettings(context),
              ),
            AppIconButton(
              icon: _copied ? Icons.check : Icons.copy_outlined,
              tooltip:
                  'Copy invite code (${formatInviteCode(household.inviteCode)})',
              onPressed: _copyCode,
            ),
            AppIconButton(
                icon: Icons.logout,
                tooltip: 'Sign out',
                onPressed: () => confirmSignOut(context, widget.onSignOut)),
            const SizedBox(width: 8),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: AppColors.slate200),
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
            children: [
              Text('Hey $firstName',
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                '${members.length} ${members.length == 1 ? 'roommate' : 'roommates'} · updates live for everyone',
                style: const TextStyle(fontSize: 14, color: AppColors.slate500),
              ),
              const SizedBox(height: 20),
              MonthPicker(
                value: _month,
                months: months,
                onChanged: (m) => setState(() => _month = m),
              ),
              const SizedBox(height: 20),
              if (_error.isNotEmpty) ...[
                AlertBox(
                    tone: AlertTone.error,
                    message: _error,
                    onDismiss: () => setState(() => _error = '')),
                const SizedBox(height: 16),
              ],
              if (state.error.isNotEmpty && _error.isEmpty) ...[
                AlertBox(tone: AlertTone.error, message: state.error),
                const SizedBox(height: 16),
              ],
              if (_notice.isNotEmpty) ...[
                AlertBox(
                    tone: AlertTone.success,
                    message: _notice,
                    onDismiss: () => setState(() => _notice = '')),
                const SizedBox(height: 16),
              ],
              body,
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => _openForm(null),
          tooltip: 'Add expense',
          backgroundColor: AppColors.indigo600,
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
          child: const Icon(Icons.add, size: 26),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BannerAdSlot(),
            NavigationBar(
              selectedIndex: _tab.index,
              onDestinationSelected: (i) =>
                  setState(() => _tab = DashTab.values[i]),
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: 'Home'),
                NavigationDestination(
                    icon: Icon(Icons.receipt_long_outlined),
                    selectedIcon: Icon(Icons.receipt_long),
                    label: 'Expenses'),
                NavigationDestination(
                    icon: Icon(Icons.handshake_outlined),
                    selectedIcon: Icon(Icons.handshake),
                    label: 'Settle'),
                NavigationDestination(
                    icon: Icon(Icons.group_outlined),
                    selectedIcon: Icon(Icons.group),
                    label: 'Flat'),
                NavigationDestination(
                    icon: Icon(Icons.history_outlined),
                    selectedIcon: Icon(Icons.history),
                    label: 'Activity'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
