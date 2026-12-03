import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

enum RecordKind {
  document('Documents'),
  health('Health records'),
  appointment('Appointments'),
  asset('Assets');

  const RecordKind(this.label);
  final String label;
}

class RecordsScreen extends ConsumerStatefulWidget {
  const RecordsScreen({super.key, this.family});
  final String? family;

  @override
  ConsumerState<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends ConsumerState<RecordsScreen> {
  RecordKind kind = RecordKind.document;
  List<Map<String, dynamic>> items = [];
  List<Map<String, dynamic>> members = [];
  bool manageAssets = false;
  bool storageEnabled = false;
  bool busy = true;
  String? error;

  FamilyApi get api => ref.read(familyApiProvider);
  String get collection => kind == RecordKind.asset ? '/assets' : '/vault';
  String get parentType => kind == RecordKind.asset ? 'asset' : 'record';

  List<Map<String, dynamic>> maps(List<dynamic> data) =>
      data.cast<Map<String, dynamic>>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => perform(load, initial: true),
    );
  }

  Future<void> load() async {
    final family = widget.family;
    final data = await Future.wait([
      api.request<List<dynamic>>(
        collection,
        query: kind == RecordKind.asset
            ? {'workspace': family}
            : {'kind': kind.name},
      ),
      if (family != null)
        api.request<List<dynamic>>('/families/$family/members'),
      api.request<Map<String, dynamic>>('/private-files/status'),
    ]);
    if (!mounted) return;
    final actor = api.session()?.user.id;
    final people = family != null
        ? maps(data[1] as List<dynamic>)
        : <Map<String, dynamic>>[];
    setState(() {
      items = maps(data.first as List<dynamic>);
      members = people.where((member) => member['id'] != actor).toList();
      manageAssets = people.any(
        (member) =>
            member['id'] == actor &&
            (member['role'] == 'owner' || member['role'] == 'admin'),
      );
      storageEnabled = (data.last as Map<String, dynamic>)['enabled'] == true;
    });
  }

  Future<void> perform(
    Future<void> Function() action, {
    bool initial = false,
  }) async {
    if (!mounted || (busy && !initial)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on Exception catch (failure) {
      if (mounted) {
        setState(() {
          if (failure is DioException &&
              (failure.response?.statusCode == 401 ||
                  (kind == RecordKind.asset &&
                      failure.response?.statusCode == 404))) {
            items = [];
          }
          error = FamilyApi.message(failure);
        });
      }
    } on StateError catch (failure) {
      if (mounted) setState(() => error = FamilyApi.message(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(Map<String, dynamic>? item) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => RecordEditor(kind: kind, item: item),
    );
    if (values == null || !mounted) return;
    await perform(() async {
      await api.request<Map<String, dynamic>>(
        item == null ? collection : '$collection/${item['id']}',
        method: item == null ? 'POST' : 'PATCH',
        body: {
          ...values,
          if (kind == RecordKind.asset) 'workspace': widget.family,
          if (kind != RecordKind.asset && item == null) 'kind': kind.name,
        },
      );
      await load();
    });
  }

  Future<void> remove(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this record?'),
        content: const Text('The record and its attachment will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await perform(() async {
      await api.request<Map<String, dynamic>>(
        '$collection/${item['id']}',
        method: 'DELETE',
        body: {if (kind == RecordKind.asset) 'workspace': widget.family},
      );
      await load();
    });
  }

  Future<void> addService(Map<String, dynamic> item) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const RecordEditor(kind: RecordKind.asset, service: true),
    );
    if (values == null) return;
    await perform(() async {
      await api.request<Map<String, dynamic>>(
        '/assets/${item['id']}/service',
        method: 'POST',
        body: {'workspace': widget.family, ...values},
      );
      await load();
    });
  }

  Future<void> upload(String id, {required bool camera}) async {
    await perform(() async {
      Uint8List? bytes;
      if (camera) {
        final image = await ImagePicker().pickImage(
          source: ImageSource.camera,
          maxWidth: 2400,
          imageQuality: 85,
        );
        if (image == null) return;
        try {
          if (await image.length() > 5000000) {
            throw StateError('Choose a file no larger than 5 MB.');
          }
          bytes = await image.readAsBytes();
        } finally {
          try {
            await File(image.path).delete();
          } on FileSystemException {
            // Android can evict the temporary camera capture before cleanup.
          }
        }
      } else {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
        );
        if (file == null) return;
        if (await file.xFile.length() > 5000000) {
          throw StateError('Choose a readable file up to 5 MB.');
        }
        final buffer = BytesBuilder();
        await for (final chunk in file.xFile.openRead()) {
          if (buffer.length + chunk.length > 5000000) {
            throw StateError('Choose a file no larger than 5 MB.');
          }
          buffer.add(chunk);
        }
        bytes = buffer.takeBytes();
      }
      await api.request<Map<String, dynamic>>(
        '/private-files/$parentType/$id/upload',
        method: 'POST',
        file: bytes,
      );
      await load();
    });
  }

  Future<void> download(String id) => perform(() async {
    final data = await api.request<Map<String, dynamic>>(
      '/private-files/$parentType/$id/download',
      method: 'POST',
    );
    final url = Uri.tryParse(data['url'] as String);
    final expected = Uri.parse(supabaseUrl);
    if (url == null ||
        url.scheme != 'https' ||
        url.origin != expected.origin ||
        !await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open the private download.');
    }
  });

  Future<void> share(String id) async {
    final recipient = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Grant read access'),
        children: members
            .map(
              (member) => SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, member['id'] as String),
                child: Text(member['name'] as String),
              ),
            )
            .toList(),
      ),
    );
    if (recipient == null) return;
    await grant(id, widget.family!, recipient, revoke: false);
  }

  Future<void> grant(
    String id,
    String family,
    String recipient, {
    required bool revoke,
  }) => perform(() async {
    await api.request<Map<String, dynamic>>(
      '/vault/$id/grants',
      method: revoke ? 'DELETE' : 'POST',
      body: {'family': family, 'recipient': recipient},
    );
    await load();
  });

  @override
  Widget build(BuildContext context) {
    final canCreate = kind != RecordKind.asset || manageAssets;
    return Scaffold(
      appBar: AppBar(title: const Text('Assets and records')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => perform(load),
          child: ListView(
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              DropdownButtonFormField<RecordKind>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'Section'),
                items: RecordKind.values
                    .where(
                      (type) =>
                          type != RecordKind.asset || widget.family != null,
                    )
                    .map(
                      (type) => DropdownMenuItem(
                        value: type,
                        child: Text(type.label),
                      ),
                    )
                    .toList(),
                onChanged: busy
                    ? null
                    : (value) {
                        if (value == null || value == kind) return;
                        setState(() {
                          kind = value;
                          items = [];
                        });
                        perform(load);
                      },
              ),
              if (busy) const LinearProgressIndicator(),
              if (error case final message?) ...[
                Semantics(liveRegion: true, child: Text(message)),
                TextButton(
                  onPressed: busy ? null : () => perform(load),
                  child: const Text('Retry'),
                ),
              ],
              if (!busy && error == null && items.isEmpty)
                const ListTile(title: Text('Nothing here yet.')),
              for (final item in items) buildRecord(item),
              if (canCreate)
                FilledButton.icon(
                  onPressed: busy ? null : () => save(null),
                  icon: const Icon(Icons.add),
                  label: const Text('Add record'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildRecord(Map<String, dynamic> item) {
    final id = item['id'] as String;
    final asset = kind == RecordKind.asset;
    final owned = asset ? manageAssets : item['owned'] == true;
    final fileReady = item['has_file'] == true;
    final shareable = kind == RecordKind.document || kind == RecordKind.health;
    final description = item['category'] as String?;
    return Card(
      child: ExpansionTile(
        title: Text((asset ? item['name'] : item['title']) as String),
        subtitle: description == null ? null : Text(description),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final entry in {
            'Model': item['model'],
            'Purchase': item['purchased_on'],
            'Warranty': item['warranty_until'],
            'Maintenance': item['maintenance_on'],
            'Date': item['occurrence_on'],
            'Renewal': item['due_on'],
            'Notes': item['notes'],
          }.entries)
            if (entry.value case final String value when value.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(entry.key),
                subtitle: Text(value),
              ),
          for (final service in maps(item['services'] as List? ?? []))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(service['notes'] as String),
              subtitle: Text(service['serviced_on'] as String),
            ),
          if (kind != RecordKind.appointment && !storageEnabled)
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Private file storage is unavailable.'),
            ),
          Wrap(
            spacing: 8,
            children: [
              if (!busy && owned)
                TextButton(
                  onPressed: () => save(item),
                  child: const Text('Edit'),
                ),
              if (!busy && owned && asset)
                TextButton(
                  onPressed: () => addService(item),
                  child: const Text('Log service'),
                ),
              if (!busy && storageEnabled && (asset || fileReady))
                TextButton(
                  onPressed: () => download(id),
                  child: const Text('Download'),
                ),
              if (!busy &&
                  storageEnabled &&
                  owned &&
                  !fileReady &&
                  kind != RecordKind.appointment) ...[
                TextButton(
                  onPressed: () => upload(id, camera: false),
                  child: const Text('Choose file'),
                ),
                TextButton(
                  onPressed: () => upload(id, camera: true),
                  child: const Text('Use camera'),
                ),
              ],
              if (!busy &&
                  owned &&
                  shareable &&
                  widget.family != null &&
                  members.isNotEmpty)
                TextButton(
                  onPressed: () => share(id),
                  child: const Text('Grant access'),
                ),
              if (!busy && owned)
                TextButton(
                  onPressed: () => remove(item),
                  child: const Text('Delete'),
                ),
            ],
          ),
          if (owned && shareable)
            for (final entry in maps(item['grants'] as List? ?? []))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Shared with ${entry['name']}'),
                trailing: TextButton(
                  onPressed: busy
                      ? null
                      : () => grant(
                          id,
                          entry['family'] as String,
                          entry['recipient'] as String,
                          revoke: true,
                        ),
                  child: const Text('Revoke'),
                ),
              ),
        ],
      ),
    );
  }
}

class RecordEditor extends StatefulWidget {
  const RecordEditor({
    super.key,
    required this.kind,
    this.item,
    this.service = false,
  });
  final RecordKind kind;
  final Map<String, dynamic>? item;
  final bool service;

  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  final form = GlobalKey<FormState>();
  final values = <String, String>{};

  TextFormField field(
    String label,
    String key, {
    String? saved,
    int limit = 120,
    bool requiredValue = false,
  }) => TextFormField(
    initialValue: widget.item?[saved ?? key] as String?,
    decoration: InputDecoration(labelText: label),
    maxLength: limit,
    validator: (text) => requiredValue && (text == null || text.trim().isEmpty)
        ? 'Enter $label'
        : null,
    onSaved: (text) {
      if (text != null && text.trim().isNotEmpty) values[key] = text.trim();
    },
  );

  Widget date(
    String label,
    String key,
    String saved, {
    bool requiredValue = false,
  }) {
    final selected = values[key] ?? widget.item?[saved] as String?;
    return FormField<String>(
      initialValue: selected,
      validator: (value) =>
          requiredValue && value == null ? 'Choose a date' : null,
      builder: (state) => ListTile(
        title: Text(label),
        subtitle: Text(state.errorText ?? selected ?? 'Select date'),
        trailing: const Icon(Icons.calendar_today),
        onTap: () async {
          final next = await showDatePicker(
            context: context,
            firstDate: DateTime(1900),
            lastDate: DateTime(2150),
            initialDate: selected == null
                ? DateTime.now()
                : DateTime.tryParse(selected),
          );
          if (next != null && mounted) {
            final formatted = next.toIso8601String().substring(0, 10);
            state.didChange(formatted);
            setState(() => values[key] = formatted);
          }
        },
      ),
      onSaved: (value) {
        if (value != null) values[key] = value;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.kind == RecordKind.asset;
    final document = widget.kind == RecordKind.document;
    return AlertDialog(
      title: Text(widget.service ? 'Log service' : widget.kind.label),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.service) ...[
                  date(
                    'Service date',
                    'servicedOn',
                    'serviced_on',
                    requiredValue: true,
                  ),
                  field(
                    'Service notes',
                    'notes',
                    limit: 1000,
                    requiredValue: true,
                  ),
                ] else ...[
                  field(
                    asset ? 'Name' : 'Title',
                    asset ? 'name' : 'title',
                    requiredValue: true,
                  ),
                  field('Category', 'category', limit: 60),
                  if (asset) ...[
                    field('Model', 'model'),
                    date('Purchased', 'purchasedOn', 'purchased_on'),
                    date('Warranty expiry', 'warrantyUntil', 'warranty_until'),
                    date('Next maintenance', 'maintenanceOn', 'maintenance_on'),
                  ] else ...[
                    if (document)
                      date('Renewal', 'dueOn', 'due_on')
                    else
                      date(
                        'Date',
                        'occurrenceOn',
                        'occurrence_on',
                        requiredValue: widget.kind == RecordKind.appointment,
                      ),
                    field('Notes', 'notes', limit: 2000),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            form.currentState!.save();
            Navigator.pop(context, values);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
