import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/services/realtime_sync_provider.dart';
import '../features/apartments/presentation/pages/apartment_detail_page.dart';
import '../features/apartments/presentation/pages/apartment_form_page.dart';
import '../features/apartments/presentation/pages/apartments_page.dart';
import '../features/authentication/presentation/pages/forgot_password_page.dart';
import '../features/authentication/presentation/pages/login_page.dart';
import '../features/authentication/presentation/pages/reset_password_page.dart';
import '../features/authentication/presentation/pages/register_page.dart';
import '../features/authentication/presentation/providers/auth_state.dart';
import '../features/building/data/building_repository.dart';
import '../features/building/presentation/pages/building_page.dart';
import '../features/building/presentation/pages/onboarding_page.dart';
import '../features/building/presentation/pages/pending_page.dart';
import '../features/authentication/presentation/providers/auth_provider.dart';
import '../features/dashboard/presentation/pages/dashboard_page.dart';
import '../features/expenses/presentation/pages/expense_form_page.dart';
import '../features/goals/presentation/pages/goal_detail_page.dart';
import '../features/goals/presentation/pages/goal_form_page.dart';
import '../features/goals/presentation/pages/goals_page.dart';
import '../features/payments/presentation/pages/payment_form_page.dart';
import '../features/payments/presentation/pages/transactions_page.dart';
import '../features/reports/presentation/pages/reports_page.dart';
import '../shared/models/charge_payment.dart';
import '../shared/models/expense.dart';
import '../shared/models/goal.dart';
import 'app_shell.dart';

abstract class AppRoutes {
  AppRoutes._();

  static const String login = '/login';
  static const String register = '/register';
  static const String forgotPassword = '/forgot-password';
  static const String resetPassword = '/reset-password';
  static const String onboarding = '/onboarding';
  static const String pending = '/pending';
  static const String building = '/building';
  static const String joinPrefix = '/join/';
  static const String dashboard = '/dashboard';
  static const String transactions = '/transactions';
  static const String goals = '/goals';
  static const String apartments = '/apartments';
  static const String reports = '/reports';

  static const String apartmentNew = '/apartments/new';
  static String apartmentDetailPath(String id) => '/apartments/$id';
  static String apartmentEditPath(String id) => '/apartments/$id/edit';

  static String paymentNewPath(String apartmentId) => '/payments/new/$apartmentId';
  static const String paymentEdit = '/payments/edit';

  static const String expenseNew = '/expenses/new';
  static const String expenseEdit = '/expenses/edit';

  static const String goalNew = '/goals/new';
  static const String goalEdit = '/goals/edit';
  static String goalDetailPath(String id) => '/goals/$id';
}

/// Bridges Riverpod auth-state changes into a [Listenable] so GoRouter can
/// re-evaluate its redirect logic whenever the signed-in state changes.
class _AuthRefreshNotifier extends ChangeNotifier {
  _AuthRefreshNotifier(Ref ref) {
    ref.listen<bool>(recoveryProvider, (previous, next) => notifyListeners());
    ref.listen<AuthState>(authProvider, (previous, next) {
      if (_key(previous) != _key(next)) {
        invalidateAllData(ref);
        notifyListeners();
      }
    });
  }
}

/// Coarse routing-relevant state: changes only when the redirect outcome can change.
String _key(AuthState? s) => switch (s) {
      null || AuthInitial() || AuthLoading() => 'unknown',
      AuthUnauthenticated() => 'out',
      AuthAuthenticated(:final memberStatus) => 'in:${memberStatus ?? 'none'}',
    };

final Provider<GoRouter> goRouterProvider = Provider<GoRouter>((ref) {
  final _AuthRefreshNotifier refreshNotifier = _AuthRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: AppRoutes.dashboard,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final AuthState auth = ref.read(authProvider);
      final String loc = state.matchedLocation;
      if (loc.startsWith(AppRoutes.joinPrefix)) return null; // handled by the join route itself
      if (ref.read(recoveryProvider)) return loc == AppRoutes.resetPassword ? null : AppRoutes.resetPassword;
      if (auth is AuthInitial || auth is AuthLoading) return null;

      const Set<String> publicPages = {AppRoutes.login, AppRoutes.register, AppRoutes.forgotPassword};
      if (auth is AuthUnauthenticated) return publicPages.contains(loc) ? null : AppRoutes.login;

      if (auth is AuthAuthenticated) {
        if (auth.hasNoBuilding) return loc == AppRoutes.onboarding ? null : AppRoutes.onboarding;
        if (auth.isPending) return loc == AppRoutes.pending ? null : AppRoutes.pending;
        const Set<String> entryPages = {AppRoutes.login, AppRoutes.register, AppRoutes.forgotPassword, AppRoutes.resetPassword, AppRoutes.onboarding, AppRoutes.pending};
        if (entryPages.contains(loc)) return AppRoutes.dashboard;
      }
      return null;
    },
    routes: [
      GoRoute(path: AppRoutes.login, builder: (context, state) => const LoginPage()),
      GoRoute(path: AppRoutes.register, builder: (context, state) => const RegisterPage()),
      GoRoute(path: AppRoutes.forgotPassword, builder: (context, state) => const ForgotPasswordPage()),
      GoRoute(path: AppRoutes.resetPassword, builder: (context, state) => const ResetPasswordPage()),
      GoRoute(path: AppRoutes.onboarding, builder: (context, state) => const OnboardingPage()),
      GoRoute(path: AppRoutes.pending, builder: (context, state) => const PendingPage()),
      GoRoute(path: AppRoutes.building, builder: (context, state) => const BuildingPage()),
      GoRoute(
        path: '/join/:code',
        redirect: (context, state) {
          ref.read(pendingInviteProvider.notifier).set(state.pathParameters['code']?.toUpperCase());
          final AuthState auth = ref.read(authProvider);
          return auth is AuthAuthenticated ? AppRoutes.dashboard : AppRoutes.register;
        },
        builder: (context, state) => const SizedBox.shrink(),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(path: AppRoutes.dashboard, builder: (context, state) => const DashboardPage()),
          GoRoute(path: AppRoutes.transactions, builder: (context, state) => const TransactionsPage()),
          GoRoute(path: AppRoutes.goals, builder: (context, state) => const GoalsPage()),
          GoRoute(path: AppRoutes.apartments, builder: (context, state) => const ApartmentsPage()),
          GoRoute(path: AppRoutes.reports, builder: (context, state) => const ReportsPage()),
        ],
      ),
      GoRoute(path: AppRoutes.apartmentNew, builder: (context, state) => const ApartmentFormPage()),
      GoRoute(path: '/apartments/:id', builder: (context, state) => ApartmentDetailPage(apartmentId: state.pathParameters['id']!)),
      GoRoute(path: '/apartments/:id/edit', builder: (context, state) => ApartmentFormPage(apartmentId: state.pathParameters['id'])),
      GoRoute(path: '/payments/new/:apartmentId', builder: (context, state) => PaymentFormPage(apartmentIdForNew: state.pathParameters['apartmentId'])),
      GoRoute(path: AppRoutes.paymentEdit, builder: (context, state) => PaymentFormPage(existingPayment: state.extra as ChargePayment?)),
      GoRoute(path: AppRoutes.expenseNew, builder: (context, state) => const ExpenseFormPage()),
      GoRoute(path: AppRoutes.expenseEdit, builder: (context, state) => ExpenseFormPage(existingExpense: state.extra as Expense?)),
      GoRoute(path: AppRoutes.goalNew, builder: (context, state) => const GoalFormPage()),
      GoRoute(path: AppRoutes.goalEdit, builder: (context, state) => GoalFormPage(existingGoal: state.extra as Goal?)),
      GoRoute(path: '/goals/:id', builder: (context, state) => GoalDetailPage(goalId: state.pathParameters['id']!)),
    ],
  );
});
