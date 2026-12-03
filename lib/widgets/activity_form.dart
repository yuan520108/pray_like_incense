import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../core/app_theme.dart';
import '../services/activities_service.dart';
import '../services/media_service.dart';

class ActivityForm extends StatefulWidget {
  final ActivitiesService service;
  final MediaService mediaService;
  const ActivityForm({
    super.key,
    required this.service,
    required this.mediaService,
  });
  @override
  State<ActivityForm> createState() => _ActivityFormState();
}

class _ActivityFormState extends State<ActivityForm> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _description = TextEditingController();
  final _picker = ImagePicker();
  final List<XFile> _images = [];
  final List<Uint8List> _previews = [];
  final Map<XFile, String> _uploaded = {};
  XFile? _cover;
  Uint8List? _coverPreview;
  DateTime? _date;
  TimeOfDay? _time;
  String? _error;
  String? _submissionStatus;
  bool _busy = false;
  bool _allowPop = false;
  bool _picking = false;
  bool get _dirty =>
      _title.text.isNotEmpty ||
      _location.text.isNotEmpty ||
      _description.text.isNotEmpty ||
      _date != null ||
      _time != null ||
      _cover != null ||
      _images.isNotEmpty;

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard activity?'),
          content: const Text('Your unsaved changes will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    _finish(false);
  }

  void _finish(bool created) {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, created);
    });
  }

  Future<void> _pick(bool cover) async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      final files = cover
          ? [
              await _picker.pickImage(
                source: ImageSource.gallery,
                maxWidth: 2048,
                maxHeight: 2048,
                imageQuality: 85,
              ),
            ].whereType<XFile>().toList()
          : await _picker.pickMultiImage(
              maxWidth: 2048,
              maxHeight: 2048,
              imageQuality: 85,
            );
      if (!mounted || files.isEmpty) return;
      if ((!cover &&
              files.length + _images.length + (_cover == null ? 0 : 1) > 10) ||
          (cover && _images.length >= 10)) {
        throw const FormatException(
          'An activity can contain up to 10 images including its cover.',
        );
      }
      final bytes = <Uint8List>[];
      for (final file in files) {
        final content = await file.readAsBytes();
        if (content.isEmpty || content.length > 5 * 1024 * 1024) {
          throw const FormatException(
            'Each image must be no larger than 5 MB.',
          );
        }
        bytes.add(content);
      }
      if (!mounted) return;
      setState(() {
        _error = null;
        if (cover) {
          _cover = files.first;
          _coverPreview = bytes.first;
        } else {
          _images.addAll(files);
          _previews.addAll(bytes);
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      _picking = false;
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: today,
      lastDate: DateTime(now.year + 10),
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 0, minute: 0),
    );
    if (time != null && mounted) setState(() => _time = time);
  }

  Future<String> _upload(XFile file) async {
    if (_uploaded.containsKey(file)) return _uploaded[file]!;
    final image = await widget.mediaService.uploadImage(
      file,
      purpose: 'activity',
    );
    _uploaded[file] = image.mediaId;
    return image.mediaId;
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (_date == null) {
      setState(() => _error = 'Please select the event date.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _submissionStatus = 'Uploading images...';
    });
    try {
      final coverId = _cover == null ? null : await _upload(_cover!);
      final imageIds = <String>[];
      for (final image in _images) {
        imageIds.add(await _upload(image));
      }
      if (!mounted) return;
      setState(() => _submissionStatus = 'Creating activity...');
      final date = _date!;
      final time = _time ?? const TimeOfDay(hour: 0, minute: 0);
      final result = await widget.service.create(
        title: _title.text,
        location: _location.text,
        description: _description.text,
        eventDate:
            '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
        eventClock:
            '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
        coverMediaId: coverId,
        mediaIds: imageIds,
      );
      if (!mounted) return;
      if (result.publishedAt == null) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Activity created'),
            content: const Text(
              'The server has not published this activity yet. It will appear in the list once published.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        if (!mounted) return;
      }
      _finish(true);
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        setState(() => _error = message);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _submissionStatus = null;
        });
      }
    }
  }

  Widget _preview(Uint8List bytes, VoidCallback remove) => Stack(
    children: [
      Image.memory(bytes, height: 140, width: 160, fit: BoxFit.cover),
      Positioned(
        top: 0,
        right: 0,
        child: IconButton(
          tooltip: 'Remove image',
          onPressed: _busy ? null : remove,
          style: IconButton.styleFrom(backgroundColor: Colors.white),
          icon: const Icon(Icons.close),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('New promotional activity'),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: _busy ? null : _leave,
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: const TextStyle(color: appGold)),
              ),
            TextFormField(
              controller: _title,
              enabled: !_busy,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Event name *',
                filled: true,
                fillColor: appCream,
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter the event name'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _location,
              enabled: !_busy,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Event location *',
                filled: true,
                fillColor: appCream,
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter the event location'
                  : null,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickDate,
                  icon: const Icon(Icons.calendar_today),
                  style: OutlinedButton.styleFrom(foregroundColor: appGold),
                  label: Text(
                    _date == null
                        ? 'Event date *'
                        : '${_date!.year}/${_date!.month}/${_date!.day}',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickTime,
                  icon: const Icon(Icons.schedule),
                  style: OutlinedButton.styleFrom(foregroundColor: appGold),
                  label: Text(_time?.format(context) ?? 'Activity time'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              enabled: !_busy,
              maxLength: 1000,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Description',
                filled: true,
                fillColor: appCream,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _pick(true),
              style: OutlinedButton.styleFrom(foregroundColor: appGold),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Choose cover image'),
            ),
            if (_coverPreview != null)
              Align(
                alignment: Alignment.centerLeft,
                child: _preview(
                  _coverPreview!,
                  () => setState(() {
                    _cover = null;
                    _coverPreview = null;
                  }),
                ),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _pick(false),
              style: OutlinedButton.styleFrom(foregroundColor: appGold),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Choose activity images'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var index = 0; index < _previews.length; index++)
                  _preview(
                    _previews[index],
                    () => setState(() {
                      _images.removeAt(index);
                      _previews.removeAt(index);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.publish),
              label: Text(
                _busy
                    ? (_submissionStatus ?? 'Submitting...')
                    : 'Create activity',
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _leave,
              child: const Text('Cancel', style: TextStyle(color: appGold)),
            ),
          ],
        ),
      ),
    ),
  );
}
