import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const callback = 'app.famnest://auth/callback';
const apiUrl = String.fromEnvironment('API_URL');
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
  const url = String.fromEnvironment('SUPABASE_URL');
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
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const AccountScreen()),
      GoRoute(path: '/families', builder: (_, _) => const FamilyScreen()),
      GoRoute(
        path: '/workspace',
        builder: (_, state) =>
            CoordinationScreen(family: state.uri.queryParameters['family']),
      ),
    ],
  );
  runApp(
    ProviderScope(
      child: MaterialApp.router(
        title: 'FamNest',
        routerConfig: router,
        theme: ThemeData(colorSchemeSeed: const Color(0xff17675e)),
        darkTheme: ThemeData.dark(),
      ),
    ),
  );
}

final authProvider = Provider((ref) => Supabase.instance.client.auth);
final dioProvider = Provider((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: apiUrl,
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );
  ref.onDispose(dio.close);
  return dio;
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
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => perform(() async {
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

  Future<dynamic> request(String path, {Map<String, String>? body}) async {
    final session = ref.read(authProvider).currentSession;
    if (session == null) throw StateError('Sign in to manage workspaces.');
    final response = await ref
        .read(dioProvider)
        .request<Map<String, dynamic>>(
          '/api/v1$path',
          data: body,
          options: Options(
            method: body == null ? 'GET' : 'POST',
            headers: {'Authorization': 'Bearer ${session.accessToken}'},
          ),
        );
    return response.data!['data'];
  }

  Future<void> load() async {
    final data = (await request('/families') as List)
        .cast<Map<String, dynamic>>();
    if (mounted) setState(() => families = data);
  }

  Future<void> select(String id) async {
    final data = (await request('/families/$id/members') as List)
        .cast<Map<String, dynamic>>();
    if (!mounted) return;
    setState(() {
      selected = id;
      members = data;
    });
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
      final result =
          await request(path, body: {field: value}) as Map<String, dynamic>;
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
              const Text('Members'),
              for (final member in members)
                ListTile(
                  title: Text(member['name'] as String),
                  subtitle: Text(member['role'] as String),
                ),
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
  final title = TextEditingController();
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
    WidgetsBinding.instance.addPostFrameCallback((_) => perform());
  }

  @override
  void dispose() {
    title.dispose();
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
    final dio = ref.read(dioProvider);
    final headers = {'Authorization': 'Bearer ${session.accessToken}'};
    try {
      if (method != 'GET') {
        await dio.request<void>(
          '/api/v1$path',
          data: {...scope, ...fields},
          options: Options(method: method, headers: headers),
        );
        if (!mounted) return;
        if (path == '/tasks') title.clear();
      }
      final response = await dio.get<Map<String, dynamic>>(
        '/api/v1/coordination',
        queryParameters: scope,
        options: Options(headers: headers),
      );
      if (mounted) {
        setState(
          () => overview = response.data!['data'] as Map<String, dynamic>,
        );
      }
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.response?.statusCode == 404 ||
            error.response?.statusCode == 401) {
          overview = null;
        }
        message = 'Could not load or update this workspace. Check access and try again.';
      });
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
                TextField(
                  controller: title,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Task name'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () {
                          if (title.text.trim().isNotEmpty) {
                            perform(
                              path: '/tasks',
                              method: 'POST',
                              fields: {'title': title.text.trim()},
                            );
                          }
                        },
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
                            (task['owner_id'] == actor ||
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
                  for (final list in entries(overview!['lists'])) ...[
                    ListTile(title: Text(list['name'] as String)),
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
