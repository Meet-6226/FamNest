import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'api.dart';
import 'design.dart';

typedef DashboardData = ({
  String name,
  List<Map<String, dynamic>> families,
  Map<String, dynamic> overview,
  List<Map<String, dynamic>> agenda,
});

final dashboardProvider = FutureProvider.autoDispose
    .family<DashboardData, String?>((ref, family) async {
      final api = ref.watch(familyApiProvider);
      final data = await Future.wait([
        api.request<Map<String, dynamic>>('/profile'),
        api.request<List<dynamic>>('/families'),
        api.request<Map<String, dynamic>>(
          '/coordination',
          query: {'family': ?family},
        ),
        api.request<List<dynamic>>(
          '/reminders/agenda',
          query: {'target': ?family},
        ),
      ]);
      final profile = data[0] as Map<String, dynamic>;
      return (
        name: (profile['displayName'] as String? ?? '').trim(),
        families: (data[1] as List<dynamic>).cast<Map<String, dynamic>>(),
        overview: data[2] as Map<String, dynamic>,
        agenda: (data[3] as List<dynamic>).cast<Map<String, dynamic>>(),
      );
    });

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key, this.family});
  final String? family;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(authProvider).currentSession == null) {
      return Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => context.go('/'),
            child: const Text('Sign in'),
          ),
        ),
      );
    }
    final provider = dashboardProvider(family);
    final dashboard = ref.watch(provider);
    void open(String path, {String? view}) =>
        context.push(scopedRoute(path, family: family, view: view));

    return Scaffold(
      appBar: AppBar(
        leading: const Padding(padding: EdgeInsets.all(9), child: NestMark()),
        title: const Text('FamNest'),
        actions: [
          IconButton(
            onPressed: () => open('/reminders'),
            icon: const Icon(Icons.notifications_outlined),
            tooltip: 'Reminders',
          ),
          IconButton(
            onPressed: () => context.push('/'),
            icon: const Icon(Icons.account_circle_outlined),
            tooltip: 'Account settings',
          ),
        ],
      ),
      bottomNavigationBar: NestNavigation(index: 0, family: family),
      body: SafeArea(
        child: dashboard.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (problem, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(FamilyApi.message(problem)),
                  TextButton(
                    onPressed: () => ref.invalidate(provider),
                    child: const Text('Retry'),
                  ),
                  if (family != null)
                    TextButton(
                      onPressed: () => context.go('/home'),
                      child: const Text('Personal workspace'),
                    ),
                ],
              ),
            ),
          ),
          data: (data) {
            final tasks = (data.overview['tasks'] as List)
                .cast<Map<String, dynamic>>();
            final lists = (data.overview['lists'] as List)
                .cast<Map<String, dynamic>>();
            final events = (data.overview['events'] as List)
                .cast<Map<String, dynamic>>();
            final openTasks = tasks.where(
              (task) => task['completed_at'] == null,
            );
            final remaining = lists
                .expand(
                  (list) =>
                      (list['items'] as List).cast<Map<String, dynamic>>(),
                )
                .where((item) => item['purchased_at'] == null)
                .length;
            return RefreshIndicator(
              onRefresh: () => ref.refresh(provider.future),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 15, 16, 28),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(family),
                    initialValue:
                        data.families.any((entry) => entry['id'] == family)
                        ? family
                        : '',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Workspace',
                      prefixIcon: Icon(Icons.group_outlined),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Personal'),
                      ),
                      for (final entry in data.families)
                        DropdownMenuItem(
                          value: entry['id'] as String,
                          child: Text(
                            entry['name'] as String,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      context.go(
                        scopedRoute(
                          '/home',
                          family: value.isEmpty ? null : value,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  NestHeader(
                    title: data.name.isEmpty
                        ? 'Your overview'
                        : 'Hello, ${data.name}',
                    icon: Icons.home_outlined,
                    detail: MaterialLocalizations.of(context)
                        .formatFullDate(DateTime.now()),
                  ),
                  DashboardCard(
                    title: 'Open tasks',
                    icon: Icons.task_alt,
                    detail: openTasks.isEmpty
                        ? 'You’re all caught up.'
                        : '${openTasks.length} to do',
                    onTap: () => open('/workspace', view: 'tasks'),
                    previews: openTasks
                        .take(3)
                        .map((task) => task['title'] as String)
                        .toList(),
                  ),
                  if (family != null)
                    DashboardCard(
                      title: 'Shopping lists',
                      icon: Icons.shopping_cart_outlined,
                      detail: '$remaining items to pick up',
                      onTap: () => open('/workspace', view: 'shopping'),
                      previews: lists
                          .take(3)
                          .map((list) => list['name'] as String)
                          .toList(),
                    ),
                  DashboardCard(
                    title: 'Upcoming events',
                    icon: Icons.calendar_month_outlined,
                    detail: events.isEmpty
                        ? 'No events on the agenda.'
                        : '${events.length} calendar entries',
                    onTap: () => open('/workspace', view: 'calendar'),
                    previews: events
                        .take(2)
                        .map((event) => event['title'] as String)
                        .toList(),
                  ),
                  DashboardCard(
                    title: 'Renewals and reminders',
                    icon: Icons.notifications_outlined,
                    detail: data.agenda.isEmpty
                        ? 'No upcoming renewals.'
                        : '${data.agenda.length} upcoming dates',
                    onTap: () => open('/reminders'),
                    previews: data.agenda
                        .take(2)
                        .map((item) => item['title'] as String)
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 7,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => context.push('/families'),
                        icon: const Icon(Icons.groups_outlined),
                        label: const Text('My family'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => open('/records'),
                        icon: const Icon(Icons.folder_outlined),
                        label: const Text('Open vault'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class DashboardCard extends StatelessWidget {
  const DashboardCard({
    super.key,
    required this.title,
    required this.icon,
    required this.detail,
    required this.onTap,
    required this.previews,
  });
  final String title;
  final IconData icon;
  final String detail;
  final VoidCallback onTap;
  final List<String> previews;

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        ListTile(
          leading: NestMark(icon: icon),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(detail),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
        for (final preview in previews)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
            child: Row(
              children: [
                const Icon(Icons.circle_outlined, size: 12),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
