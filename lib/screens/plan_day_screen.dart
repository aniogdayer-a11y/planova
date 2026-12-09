import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/planner_provider.dart';
import '../services/gemini_service.dart';
import '../services/scan_service.dart';
import '../services/scheduler_service.dart';
import '../widgets/planner_actions.dart';
import '../theme/app_colors.dart';

enum _ScanSource { camera, file }

class PlanDayScreen extends StatefulWidget {
  final ScanService? scanService;
  const PlanDayScreen({super.key, this.scanService});
  @override
  State<PlanDayScreen> createState() => _PlanDayScreenState();
}

class _PlanDayScreenState extends State<PlanDayScreen> {
  final _taskController = TextEditingController();
  late final ScanService _scanner = widget.scanService ?? ScanService();
  bool _scanning = false;

  bool get _hasCamera =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    _taskController.dispose();
    super.dispose();
  }

  bool _addTask(PlannerProvider planner) {
    final names = _taskController.text
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (!planner.addDraftTasks(names)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Names must be unique, up to 200 tasks.')),
      );
      return false;
    }
    _taskController.clear();
    return true;
  }

  Future<void> _pickTime(PlannerProvider planner) async {
    final current = SchedulerService.parseTimeString(planner.draftStartTime);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(alwaysUse24HourFormat: planner.is24Hour),
        child: child!,
      ),
    );
    if (picked != null) {
      planner.setDraftStartTime(
        SchedulerService.formatTime(
          DateTime(2000, 1, 1, picked.hour, picked.minute),
        ),
      );
    }
  }

  Future<void> _generate(PlannerProvider planner) async {
    if (_taskController.text.trim().isNotEmpty && !_addTask(planner)) return;
    FocusScope.of(context).unfocus();
    if (await plannerAction(context, planner.generateAndSaveDraft) && mounted) {
      if (planner.generationNotice != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(planner.generationNotice!)));
      }
      Navigator.pop(context);
    }
  }

  Future<void> _chooseSource() async {
    if (!_hasCamera) return _scan(_ScanSource.file);
    final source = await showModalBottomSheet<_ScanSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Camera'),
              onTap: () => Navigator.pop(context, _ScanSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Photo or PDF'),
              onTap: () => Navigator.pop(context, _ScanSource.file),
            ),
          ],
        ),
      ),
    );
    if (source != null) await _scan(source);
  }

  Future<({Uint8List bytes, String mime})?> _pick(_ScanSource source) async {
    if (source == _ScanSource.camera) {
      final XFile? photo;
      try {
        photo = await ImagePicker().pickImage(
          source: ImageSource.camera,
          maxWidth: 2000,
          imageQuality: 85,
        );
      } catch (_) {
        throw const GeminiException('Camera unavailable. Allow camera access.');
      }
      if (photo == null) return null;
      return (bytes: await photo.readAsBytes(), mime: 'image/jpeg');
    }
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ScanService.extensions,
      withData: true,
    );
    final file = result?.files.single;
    if (file == null) return null;
    final mime = ScanService.mimeTypeFor(file.name);
    if (mime == null || file.bytes == null) {
      throw const GeminiException('Choose a JPG, PNG, WebP or PDF.');
    }
    return (bytes: file.bytes!, mime: mime);
  }

  Future<void> _scan(_ScanSource source) async {
    final planner = context.read<PlannerProvider>();
    var scanned = false;
    final ok = await plannerAction(context, () async {
      final picked = await _pick(source);
      if (picked == null) return;
      if (mounted) setState(() => _scanning = true);
      try {
        planner.addScannedTasks(await _scanner.scan(picked.bytes, picked.mime));
        scanned = true;
      } finally {
        if (mounted) setState(() => _scanning = false);
      }
    });
    if (ok && scanned && mounted) await _generate(planner);
  }

  @override
  Widget build(BuildContext context) {
    final planner = context.watch<PlannerProvider>();
    final busy = planner.isGenerating || planner.isSaving || _scanning;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(DateFormat('EEE, MMM d').format(planner.draftDate)),
          actions: [
            IconButton(
              tooltip: 'Scan',
              onPressed: busy ? null : _chooseSource,
              icon: const Icon(Icons.document_scanner_outlined),
            ),
          ],
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed:
                          busy ||
                              (planner.draftTasks.isEmpty &&
                                  _taskController.text.trim().isEmpty)
                          ? null
                          : () => _generate(planner),
                      child: Text(
                        _scanning
                            ? 'Scanning...'
                            : planner.isSaving
                            ? 'Saving...'
                            : planner.isGenerating
                            ? planner.generationLabel
                            : 'Generate plan',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: busy,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: CustomScrollView(
                  slivers: [
                    if (busy)
                      const SliverToBoxAdapter(child: LinearProgressIndicator()),
                    SliverPadding(
                      padding: const EdgeInsets.all(20),
                      sliver: SliverList.list(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _taskController,
                                  maxLength: 40200,
                                  minLines: 1,
                                  maxLines: 5,
                                  keyboardType: TextInputType.multiline,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  onSubmitted: (_) => _addTask(planner),
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    hintText: 'Add a task',
                                    counterText: '',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton.filled(
                                tooltip: 'Add task',
                                onPressed: () => _addTask(planner),
                                icon: const Icon(Icons.add),
                                style: IconButton.styleFrom(
                                  minimumSize: const Size(50, 50),
                                ),
                              ),
                            ],
                          ),
                          if (planner.draftTasks.isEmpty) ...[
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: _chooseSource,
                              icon: const Icon(Icons.document_scanner_outlined),
                              label: const Text('Scan schedule'),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final task = planner.draftTasks[index];
                          final durations = {
                            0,
                            1,
                            5,
                            10,
                            15,
                            30,
                            45,
                            60,
                            90,
                            120,
                            task.durationMinutes,
                          }.toList()..sort();
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              border: Border.all(color: AppColors.border),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    task.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                DropdownButton<int>(
                                  value: task.durationMinutes,
                                  underline: const SizedBox.shrink(),
                                  items: durations
                                      .map(
                                        (duration) => DropdownMenuItem(
                                          value: duration,
                                          child: Text(
                                            duration == 0
                                                ? 'Auto'
                                                : '$duration min',
                                            style: const TextStyle(
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (value) {
                                    if (value != null &&
                                        value != task.durationMinutes) {
                                      planner.setDraftDuration(index, value);
                                    }
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Remove ${task.title}',
                                  onPressed: () =>
                                      planner.removeDraftTask(index),
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                              ],
                            ),
                          );
                        }, childCount: planner.draftTasks.length),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.all(20),
                      sliver: SliverList.list(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Start'),
                            trailing: Text(
                              planner.displayTime(planner.draftStartTime),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onTap: () => _pickTime(planner),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Breaks'),
                            value: planner.draftHasBreaks,
                            onChanged: planner.setDraftHasBreaks,
                          ),
                          if (planner.draftHasBreaks)
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButton<int>(
                                    isExpanded: true,
                                    value: planner.draftBreakCount,
                                    items: [1, 2, 3]
                                        .map(
                                          (n) => DropdownMenuItem(
                                            value: n,
                                            child: Text(
                                              '$n break${n == 1 ? '' : 's'}',
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (n) {
                                      if (n != null) {
                                        planner.setDraftBreakCount(n);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: DropdownButton<int>(
                                    isExpanded: true,
                                    value: planner.draftBreakDuration,
                                    items:
                                        ({5, 10, 15, planner.draftBreakDuration}
                                                .toList()
                                              ..sort())
                                            .map(
                                              (n) => DropdownMenuItem(
                                                value: n,
                                                child: Text('$n min'),
                                              ),
                                            )
                                            .toList(),
                                    onChanged: (n) {
                                      if (n != null) {
                                        planner.setDraftBreakDuration(n);
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
