import 'package:flutter/material.dart';

class EntryDialog extends StatefulWidget {
  const EntryDialog({
    super.key,
    required this.heading,
    required this.label,
    this.quantity = false,
    this.task = false,
    this.event = false,
    this.members = const [],
  });

  final String heading;
  final String label;
  final bool quantity;
  final bool task;
  final bool event;
  final List<Map<String, dynamic>> members;

  @override
  State<EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<EntryDialog> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  final quantity = TextEditingController();
  String recurrence = '';
  String? assignee;
  DateTime? due;
  bool missingDate = false;

  @override
  void dispose() {
    title.dispose();
    quantity.dispose();
    super.dispose();
  }

  Future<void> chooseDate() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: due ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(2150),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(due ?? now),
    );
    if (time == null || !mounted) return;
    setState(() {
      due = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      missingDate = false;
    });
  }

  void save() {
    if (!form.currentState!.validate()) return;
    if ((widget.event || recurrence.isNotEmpty) && due == null) {
      setState(() => missingDate = true);
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'title': title.text.trim(),
      if (widget.quantity && quantity.text.trim().isNotEmpty)
        'quantity': quantity.text.trim(),
      if (due != null)
        (widget.event ? 'startsAt' : 'dueAt'): due!.toUtc().toIso8601String(),
      if (recurrence.isNotEmpty) 'cadence': recurrence,
      if (assignee != null && assignee!.isNotEmpty) 'assignee': assignee,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.heading),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: title,
                maxLength: 120,
                decoration: InputDecoration(labelText: widget.label),
                validator: (text) => text == null || text.trim().isEmpty
                    ? 'Enter a name.'
                    : null,
              ),
              if (widget.quantity)
                TextFormField(
                  controller: quantity,
                  maxLength: 40,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              if (widget.task || widget.event)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: chooseDate,
                  title: Text(widget.event ? 'Starts' : 'Due date'),
                  subtitle: Text(
                    missingDate
                        ? 'Choose a date and time.'
                        : due?.toString().substring(0, 16) ??
                              'Select date and time',
                  ),
                  trailing: const Icon(Icons.calendar_today),
                ),
              if (widget.task)
                DropdownButtonFormField<String>(
                  initialValue: recurrence,
                  decoration: const InputDecoration(labelText: 'Repeats'),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('Never')),
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                    DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                  ],
                  onChanged: (value) =>
                      setState(() => recurrence = value ?? ''),
                ),
              if (widget.task && widget.members.isNotEmpty)
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Assignee'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Unassigned'),
                    ),
                    for (final member in widget.members)
                      DropdownMenuItem(
                        value: member['id'] as String,
                        child: Text(member['name'] as String),
                      ),
                  ],
                  onChanged: (value) => setState(() => assignee = value),
                ),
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
      FilledButton(onPressed: save, child: const Text('Save')),
    ],
  );
}
