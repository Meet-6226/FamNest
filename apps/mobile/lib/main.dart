import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'api.dart';
import 'entry_dialog.dart';
import 'push.dart';
import 'records.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const callback = 'app.famnest://auth/callback';
const googleEnabled = bool.fromEnvironment('GOOGLE_SIGN_IN');

class SecureSession extends LocalStorage {
  const SecureSession();
  static const storage = FlutterSecureStorage();
  static const key = 'famnest.session';

  @override
  Future<void> initialize() async {}
  @override
  Future<String?> accessToken() => storage.read(key: key);
  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<void> persistSession(String value) =>
      storage.write(key: key, value: value);
  @override
  Future<void> removePersistedSession() => storage.delete(key: key);
}

bool validEndpoint(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.host.isNotEmpty &&
      (uri.scheme == 'https' || (kDebugMode && uri.scheme == 'http'));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = supabaseUrl;
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (!validEndpoint(url) || key.isEmpty || !validEndpoint(apiUrl)) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text(
              'Set the FamNest API and Supabase configuration to continue.',
            ),
          ),
        ),
      ),
    );
    return;
  }
  await Supabase.initialize(
    url: url,
    publishableKey: key,
    authOptions: const FlutterAuthClientOptions(localStorage: SecureSession()),
  );
  FirebaseMessaging? messaging;
  try {
    messaging = await configurePush();
  } on Exception {
    // An unconfigured messaging integration must not block account access.
  }
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const AccountScreen()),
      GoRoute(path: '/families', builder: (_, _) => const FamilyScreen()),
      GoRoute(path: '/reminders', builder: (_, _) => const ReminderScreen()),
      GoRoute(
        path: '/records',
        builder: (_, state) =>
            RecordsScreen(family: state.uri.queryParameters['family']),
      ),
      GoRoute(
        path: '/workspace',
        builder: (_, state) =>
            CoordinationScreen(family: state.uri.queryParameters['family']),
      ),
    ],
  );
  runApp(
    ProviderScope(
      overrides: [messagingProvider.overrideWithValue(messaging)],
      child: MaterialApp.router(
        title: 'FamNest',
        routerConfig: router,
        theme: ThemeData(colorSchemeSeed: const Color(0xff17675e)),
        darkTheme: ThemeData.dark(),
      ),
    ),
  );
  if (messaging != null) {
    void openInbox(RemoteMessage message) {
      if (message.data['reminderId'] != null &&
          Supabase.instance.client.auth.currentSession != null) {
        router.go('/reminders');
      }
    }

    FirebaseMessaging.onMessageOpenedApp.listen(openInbox);
    unawaited(
      messaging.getInitialMessage().then((message) {
        if (message != null) openInbox(message);
      }, onError: (Object _) {}),
    );
  }
}

final messagingProvider = Provider<FirebaseMessaging?>((ref) => null);
final pushProvider = Provider<AndroidPush?>((ref) {
  final messaging = ref.watch(messagingProvider);
  if (messaging == null) return null;
  return AndroidPush(
    messaging,
    ref.watch(dioProvider),
    () => ref.read(authProvider).currentSession,
  );
});

enum AuthForm { login, register, forgot, reset }

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  final displayName = TextEditingController();
  final timezone = TextEditingController();
  AuthForm form = AuthForm.login;
  String? message;
  Session? session;
  late final StreamSubscription<AuthState> subscription;
  bool busy = false;
  bool profileLoaded = false;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authProvider);
    session = auth.currentSession;
    unawaited(restorePush());
    subscription = auth.onAuthStateChange.listen(
      (state) {
        final changedUser = state.session?.user.id != session?.user.id;
        setState(() {
          session = state.session;
          if (changedUser) {
            profileLoaded = false;
            displayName.clear();
            timezone.clear();
          }
          if (state.event == AuthChangeEvent.passwordRecovery) {
            form = AuthForm.reset;
          }
        });
        if (changedUser && session != null && form != AuthForm.reset) {
          WidgetsBinding.instance.addPostFrameCallback((_) => loadProfile());
        }
      },
      onError: (Object _) {
        if (mounted) {
          setState(
            () => message = 'Session unavailable. Try signing in again.',
          );
        }
      },
    );
    if (session != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => loadProfile());
    }
  }

  Future<void> restorePush() async {
    try {
      await ref.read(pushProvider)?.resume();
    } on Exception {
      // Push registration can be retried without interrupting sign-in.
    }
  }

  @override
  void dispose() {
    subscription.cancel();
    email.dispose();
    password.dispose();
    displayName.dispose();
    timezone.dispose();
    super.dispose();
  }

  Future<void> perform(Future<void> Function() operation) async {
    if (!mounted || busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await operation();
    } on Exception {
      if (mounted) {
        setState(
          () => message = 'Could not complete the request. Check your details and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> requestProfile({bool save = false}) async {
    final authSession = ref.read(authProvider).currentSession;
    if (authSession == null) return;
    final response = await ref
        .read(dioProvider)
        .request<Map<String, dynamic>>(
          '/api/v1/profile',
          data: save
              ? {'displayName': displayName.text, 'timezone': timezone.text}
              : null,
          options: Options(
            method: save ? 'PATCH' : 'GET',
            headers: {'Authorization': 'Bearer ${authSession.accessToken}'},
          ),
        );
    if (!mounted || session?.user.id != authSession.user.id) return;
    final profile = response.data!['data'] as Map<String, dynamic>;
    setState(() {
      profileLoaded = true;
      displayName.text = profile['displayName'] as String;
      timezone.text = profile['timezone'] as String;
      if (save) message = 'Profile saved.';
    });
  }

  Future<void> loadProfile() => perform(requestProfile);

  Future<void> submit() async {
    final selectedForm = form;
    await perform(() async {
      final auth = ref.read(authProvider);
      switch (selectedForm) {
        case AuthForm.login:
          await auth.signInWithPassword(
            email: email.text.trim(),
            password: password.text,
          );
          await requestProfile();
        case AuthForm.register:
          await auth.signUp(
            email: email.text.trim(),
            password: password.text,
            emailRedirectTo: callback,
          );
          if (mounted) {
            setState(
              () => message = 'Check your inbox to verify your account.',
            );
          }
        case AuthForm.forgot:
          await auth.resetPasswordForEmail(
            email.text.trim(),
            redirectTo: callback,
          );
          if (mounted) {
            setState(() => message = 'Check your inbox for a recovery link.');
          }
        case AuthForm.reset:
          await auth.updateUser(UserAttributes(password: password.text));
          if (!mounted) return;
          setState(() => form = AuthForm.login);
          await requestProfile();
      }
      if (mounted) password.clear();
    });
  }

  void choose(AuthForm value) => setState(() {
    form = value;
    password.clear();
    message = null;
  });

  @override
  Widget build(BuildContext context) {
    final signedIn = session != null && form != AuthForm.reset;
    final title = signedIn
        ? 'Your profile'
        : switch (form) {
            AuthForm.login => 'Sign in',
            AuthForm.register => 'Create account',
            AuthForm.forgot => 'Send recovery link',
            AuthForm.reset => 'Update password',
          };
    return Scaffold(
      appBar: AppBar(title: const Text('FamNest')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 20),
                if (busy) const LinearProgressIndicator(),
                if (message case final text?)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(liveRegion: true, child: Text(text)),
                  ),
                if (signedIn) ...[
                  if (profileLoaded) ...[
                    TextField(
                      controller: displayName,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                      ),
                      maxLength: 80,
                    ),
                    TextField(
                      controller: timezone,
                      decoration: const InputDecoration(labelText: 'Time zone'),
                      maxLength: 64,
                    ),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => perform(() => requestProfile(save: true)),
                      child: const Text('Save profile'),
                    ),
                  ] else if (!busy)
                    OutlinedButton(
                      onPressed: loadProfile,
                      child: const Text('Load profile'),
                    ),
                  OutlinedButton(
                    onPressed: busy ? null : () => context.push('/families'),
                    child: const Text('Family workspaces'),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : () => context.push('/workspace'),
                    child: const Text('Personal tasks and agenda'),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : () => context.push('/records'),
                    child: const Text('Document vault and health records'),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : () => context.push('/reminders'),
                    child: const Text('Reminder inbox'),
                  ),
                  if (ref.watch(pushProvider) != null)
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => perform(() async {
                              await ref.read(pushProvider)?.enable();
                              if (mounted) {
                                setState(
                                  () => message =
                                      'Reminders enabled on this device.',
                                );
                              }
                            }),
                      child: const Text('Enable Android reminders'),
                    ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => perform(() async {
                            await ref.read(pushProvider)?.detach();
                            if (!mounted) return;
                            await ref
                                .read(authProvider)
                                .signOut(scope: SignOutScope.local);
                            if (mounted) choose(AuthForm.login);
                          }),
                    child: const Text('Sign out'),
                  ),
                ] else ...[
                  if (form != AuthForm.reset)
                    TextField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                  if (form != AuthForm.forgot)
                    TextField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password'),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(title),
                  ),
                  if (form != AuthForm.reset) ...[
                    if (googleEnabled)
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => perform(() async {
                                await ref
                                    .read(authProvider)
                                    .signInWithOAuth(
                                      OAuthProvider.google,
                                      redirectTo: callback,
                                    );
                              }),
                        child: const Text('Continue with Google'),
                      ),
                    if (form != AuthForm.login)
                      TextButton(
                        onPressed: busy ? null : () => choose(AuthForm.login),
                        child: const Text('Back to sign in'),
                      ),
                    if (form == AuthForm.login) ...[
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => choose(AuthForm.register),
                        child: const Text('Register'),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => choose(AuthForm.forgot),
                        child: const Text('Forgot password'),
                      ),
                    ],
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FamilyScreen extends ConsumerStatefulWidget {
  const FamilyScreen({super.key});

  @override
  ConsumerState<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends ConsumerState<FamilyScreen> {
  final name = TextEditingController();
  final code = TextEditingController();
  List<Map<String, dynamic>> families = [];
  List<Map<String, dynamic>> members = [];
  List<Map<String, dynamic>> invitations = [];
  String? role;
  FamilyApi get api => ref.read(familyApiProvider);
  String? selected;
  String? message;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => run(load, initial: true),
    );
  }

  @override
  void dispose() {
    name.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final data = (await api.request<List<dynamic>>('/families'))
        .cast<Map<String, dynamic>>();
    if (!mounted) return;
    setState(() {
      families = data;
      if (!families.any((family) => family['id'] == selected)) {
        selected = null;
        members = [];
        invitations = [];
        role = null;
      }
    });
  }

  Future<void> select(String id) async {
    final actor = api.session()?.user.id;
    final people = (await api.request<List<dynamic>>('/families/$id/members'))
        .cast<Map<String, dynamic>>();
    final currentRole = people
        .where((person) => person['id'] == actor)
        .map((person) => person['role'] as String)
        .firstOrNull;
    final pending = currentRole == 'owner' || currentRole == 'admin'
        ? (await api.request<List<dynamic>>('/families/$id/invitations'))
              .cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];
    if (!mounted) return;
    setState(() {
      selected = id;
      members = people;
      invitations = pending;
      role = currentRole;
    });
  }

  Future<void> change(
    String path,
    String method, {
    Map<String, dynamic> body = const {},
  }) async {
    await run(() async {
      await api.request<Map<String, dynamic>>(path, method: method, body: body);
      await load();
      final family = selected;
      if (family != null && mounted) await select(family);
    });
  }

  Future<void> invite(String family) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const EntryDialog(
        heading: 'Invite family member',
        label: 'Verified email address',
      ),
    );
    if (values == null || !mounted) return;
    await run(() async {
      final invitation = await api.request<Map<String, dynamic>>(
        '/families/$family/invitations',
        method: 'POST',
        body: {'email': values['title']},
      );
      await select(family);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Invitation code'),
          content: SelectableText(invitation['token'] as String),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> manageMember(String family, Map<String, dynamic> member) async {
    final id = member['id'] as String;
    final self = id == api.session()?.user.id;
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(member['name'] as String),
        children: [
          if (role == 'owner') ...[
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, 'role'),
              child: Text(
                member['role'] == 'admin' ? 'Make member' : 'Make admin',
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, 'transfer'),
              child: const Text('Transfer ownership'),
            ),
          ],
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'remove'),
            child: Text(self ? 'Leave family' : 'Remove member'),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'role') {
      await change(
        '/families/$family/members/$id',
        'PATCH',
        body: {'role': member['role'] == 'admin' ? 'member' : 'admin'},
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          action == 'transfer'
              ? 'Transfer ownership?'
              : self
              ? 'Leave this family?'
              : 'Remove this member?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (action == 'transfer') {
      await change('/families/$family/transfer/$id', 'POST');
    } else {
      await change('/families/$family/members/$id', 'DELETE');
    }
  }

  Future<void> run(
    Future<void> Function() operation, {
    bool initial = false,
  }) async {
    if (!mounted || (busy && !initial)) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await operation();
    } on DioException {
      if (mounted) {
        setState(
          () =>
              message = 'The request failed. Check your access and try again.',
        );
      }
    } on StateError catch (error) {
      if (mounted) setState(() => message = error.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit(
    String path,
    String field,
    TextEditingController controller,
  ) async {
    final value = controller.text.trim();
    if (value.isEmpty) return;
    await run(() async {
      final result = await api.request<Map<String, dynamic>>(
        path,
        method: 'POST',
        body: {field: value},
      );
      if (!mounted) return;
      controller.clear();
      await load();
      if (!mounted) return;
      if (path == '/invitations/reject') {
        setState(() => message = 'Invitation declined.');
      } else {
        await select(result['id'] as String);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Family workspaces')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (busy) const LinearProgressIndicator(),
            if (message case final text?)
              Semantics(liveRegion: true, child: Text(text)),
            for (final family in families)
              ListTile(
                title: Text(family['name'] as String),
                subtitle: Text(family['role'] as String),
                selected: selected == family['id'],
                onTap: busy
                    ? null
                    : () => run(() => select(family['id'] as String)),
              ),
            if (selected case final family?) ...[
              OutlinedButton(
                onPressed: () => context.push(
                  Uri(
                    path: '/workspace',
                    queryParameters: {'family': family},
                  ).toString(),
                ),
                child: const Text('Tasks, shopping, and agenda'),
              ),
              OutlinedButton(
                onPressed: () => context.push(
                  Uri(
                    path: '/records',
                    queryParameters: {'family': family},
                  ).toString(),
                ),
                child: const Text('Assets and records'),
              ),
              const Text('Members'),
              for (final member in members)
                ListTile(
                  title: Text(member['name'] as String),
                  subtitle: Text(member['role'] as String),
                  trailing:
                      member['role'] != 'owner' &&
                          (role == 'owner' ||
                              member['id'] == api.session()?.user.id)
                      ? IconButton(
                          tooltip: 'Manage member',
                          icon: const Icon(Icons.more_horiz),
                          onPressed: busy
                              ? null
                              : () => manageMember(family, member),
                        )
                      : null,
                ),
              if (role == 'owner' || role == 'admin') ...[
                OutlinedButton(
                  onPressed: busy ? null : () => invite(family),
                  child: const Text('Invite family member'),
                ),
                for (final invitation in invitations)
                  ListTile(
                    title: Text(invitation['email'] as String),
                    subtitle: const Text('Pending invitation'),
                    trailing: TextButton(
                      onPressed: busy
                          ? null
                          : () => change(
                              '/families/$family/invitations/${invitation['id']}',
                              'DELETE',
                            ),
                      child: const Text('Cancel'),
                    ),
                  ),
              ],
            ],
            TextField(
              controller: name,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Family name'),
            ),
            FilledButton(
              onPressed: busy ? null : () => submit('/families', 'name', name),
              child: const Text('Create family'),
            ),
            TextField(
              controller: code,
              maxLength: 64,
              decoration: const InputDecoration(labelText: 'Invitation code'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => submit('/invitations/accept', 'token', code),
              child: const Text('Accept invitation'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => submit('/invitations/reject', 'token', code),
              child: const Text('Decline invitation'),
            ),
            if (message != null)
              TextButton(
                onPressed: busy ? null : () => run(load),
                child: const Text('Reload workspaces'),
              ),
          ],
        ),
      ),
    );
  }
}

class CoordinationScreen extends ConsumerStatefulWidget {
  const CoordinationScreen({super.key, this.family});
  final String? family;

  @override
  ConsumerState<CoordinationScreen> createState() => _CoordinationScreenState();
}

class _CoordinationScreenState extends ConsumerState<CoordinationScreen> {
  RealtimeChannel? channel;
  Timer? refresh;
  List<Map<String, dynamic>> members = [];
  List<Map<String, dynamic>> extraAgenda = [];
  bool manager = false;
  Map<String, dynamic>? overview;
  String? message;
  bool busy = false;

  Map<String, String> get scope {
    final family = widget.family;
    return family == null ? {} : {'family': family};
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(perform());
      final family = widget.family;
      if (family == null) return;
      channel = Supabase.instance.client
          .channel('workspace:$family')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'workspace_signals',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'family_id',
              value: family,
            ),
            callback: (_) => unawaited(perform()),
          )
          .subscribe();
      refresh = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(perform()),
      );
    });
  }

  @override
  void dispose() {
    refresh?.cancel();
    final subscription = channel;
    if (subscription != null) {
      unawaited(Supabase.instance.client.removeChannel(subscription));
    }
    super.dispose();
  }

  Future<void> perform({
    String path = '/coordination',
    String method = 'GET',
    Map<String, dynamic> fields = const {},
  }) async {
    if (busy || !mounted) return;
    final session = ref.read(authProvider).currentSession;
    if (session == null) {
      context.go('/');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    final api = ref.read(familyApiProvider);
    try {
      if (method != 'GET') {
        await api.request<Map<String, dynamic>>(
          path,
          method: method,
          body: {...scope, ...fields},
        );
      }
      final family = widget.family;
      final data = await Future.wait([
        api.request<Map<String, dynamic>>('/coordination', query: scope),
        api.request<List<dynamic>>(
          '/reminders/agenda',
          query: {'target': ?family},
        ),
        if (family != null)
          api.request<List<dynamic>>('/families/$family/members'),
      ]);
      if (mounted) {
        setState(() {
          overview = data[0] as Map<String, dynamic>;
          extraAgenda = entries(data[1]);
          members = family == null ? [] : entries(data[2]);
          manager = members.any(
            (item) =>
                item['id'] == session.user.id &&
                (item['role'] == 'owner' || item['role'] == 'admin'),
          );
        });
      }
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.response?.statusCode == 404 ||
            error.response?.statusCode == 401) {
          overview = null;
        }
        message = FamilyApi.message(error);
      });
    } on StateError catch (error) {
      if (mounted) {
        setState(() {
          overview = null;
          message = error.message;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Map<String, dynamic>> entries(dynamic value) =>
      (value as List? ?? const []).cast<Map<String, dynamic>>();

  String dateLabel(dynamic value) {
    if (value is! String) return '';
    final utc = DateTime.parse(value).toUtc().toIso8601String();
    return '${utc.replaceFirst('T', ' ').substring(0, 16)} UTC';
  }

  Future<void> add(
    String path,
    String heading,
    String label, {
    bool task = false,
    bool event = false,
    bool quantity = false,
  }) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => EntryDialog(
        heading: heading,
        label: label,
        task: task,
        event: event,
        quantity: quantity,
        members: members,
      ),
    );
    if (values != null && mounted) {
      await perform(path: path, method: 'POST', fields: values);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(authProvider).currentUser?.id;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.family == null ? 'Personal workspace' : 'Family workspace',
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: perform,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (message case final text?) Text(text),
              if (overview != null) ...[
                Text('Tasks', style: Theme.of(context).textTheme.titleLarge),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () =>
                            add('/tasks', 'Add task', 'Task name', task: true),
                  child: const Text('Add task'),
                ),
                for (final task in entries(overview!['tasks']))
                  ListTile(
                    title: Text(task['title'] as String),
                    subtitle: Text(
                      task['completed_at'] != null
                          ? 'Completed'
                          : dateLabel(task['due_at']),
                    ),
                    trailing:
                        task['completed_at'] == null &&
                            (manager ||
                                task['owner_id'] == actor ||
                                task['assigned_to'] == actor)
                        ? TextButton(
                            onPressed: busy
                                ? null
                                : () => perform(
                                    path: '/tasks/${task['id']}/complete',
                                    method: 'POST',
                                  ),
                            child: const Text('Complete'),
                          )
                        : null,
                  ),
                if (widget.family != null) ...[
                  Text(
                    'Shopping',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => add('/shopping-lists', 'New list', 'List name'),
                    child: const Text('Create shopping list'),
                  ),
                  for (final list in entries(overview!['lists'])) ...[
                    ListTile(
                      title: Text(list['name'] as String),
                      trailing: IconButton(
                        tooltip: 'Add shopping item',
                        onPressed: busy
                            ? null
                            : () => add(
                                '/shopping-lists/${list['id']}/items',
                                'Add item',
                                'Item name',
                                quantity: true,
                              ),
                        icon: const Icon(Icons.add),
                      ),
                    ),
                    for (final item in entries(list['items']))
                      CheckboxListTile(
                        title: Text(item['label'] as String),
                        subtitle: item['quantity'] is String
                            ? Text(item['quantity'] as String)
                            : null,
                        value: item['purchased_at'] != null,
                        onChanged: busy
                            ? null
                            : (value) => perform(
                                path:
                                    '/shopping-lists/${list['id']}/items/${item['id']}',
                                method: 'PATCH',
                                fields: {'purchased': value == true},
                              ),
                      ),
                  ],
                ],
                Text(
                  'Calendar agenda',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => add(
                          '/events',
                          'New event',
                          'Event name',
                          event: true,
                        ),
                  child: const Text('Add calendar event'),
                ),
                for (final event in extraAgenda)
                  ListTile(
                    title: Text(event['title'] as String),
                    subtitle: Text('${event['due_on']} · All day'),
                  ),
                for (final event in entries(overview!['events']))
                  ListTile(
                    title: Text(event['title'] as String),
                    subtitle: Text(dateLabel(event['starts_at'])),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

final reminderInbox = FutureProvider.autoDispose<List<Map<String, dynamic>>>((
  ref,
) async {
  final session = ref.watch(authProvider).currentSession;
  if (session == null) throw StateError('Sign in to view reminders.');
  final response = await ref
      .watch(dioProvider)
      .get<Map<String, dynamic>>(
        '/api/v1/reminders',
        options: Options(
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
        ),
      );
  final data = response.data!['data'] as Map<String, dynamic>;
  return (data['inbox'] as List).cast<Map<String, dynamic>>();
});

class ReminderScreen extends ConsumerWidget {
  const ReminderScreen({super.key});

  Future<void> markRead(BuildContext context, WidgetRef ref, String id) async {
    try {
      await ref
          .read(familyApiProvider)
          .request<Map<String, dynamic>>(
            '/reminders/$id/read',
            method: 'POST',
            body: {},
          );
      ref.invalidate(reminderInbox);
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update the reminder.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(reminderInbox);
    return Scaffold(
      appBar: AppBar(title: const Text('Reminder inbox')),
      body: inbox.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(reminderInbox),
            child: const Text('Reload reminders'),
          ),
        ),
        data: (items) => RefreshIndicator(
          onRefresh: () => ref.refresh(reminderInbox.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (items.isEmpty)
                const ListTile(title: Text('No reminders yet.')),
              for (final item in items)
                ListTile(
                  leading: Icon(
                    item['read_at'] == null
                        ? Icons.notifications
                        : Icons.notifications_none,
                  ),
                  title: Text(item['title'] as String),
                  subtitle: Text(item['due_on'] as String),
                  trailing: item['read_at'] == null
                      ? TextButton(
                          onPressed: () =>
                              markRead(context, ref, item['id'] as String),
                          child: const Text('Mark as read'),
                        )
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
