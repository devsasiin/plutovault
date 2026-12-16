import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/storage/vault_file_service.dart';
import '../../core/storage/vault_recovery_service.dart';
import '../../core/storage/vault_storage_service.dart';
import '../../core/theme/vault_theme.dart';
import '../dashboard/dashboard_page.dart';
import 'vault_backup_picker.dart';
import 'vault_session.dart';

class VaultGate extends StatefulWidget {
  const VaultGate({
    super.key,
    this.store,
    required this.backupPicker,
    required this.inactivity,
  });

  final VaultFileService? store;
  final VaultBackupPicker backupPicker;
  final Duration inactivity;

  @override
  State<VaultGate> createState() => _VaultGateState();
}

class _VaultGateState extends State<VaultGate> with WidgetsBindingObserver {
  late final VaultSession _session;
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  File? _importSource;
  bool _export = false;
  bool _picking = false;
  String? _fileMessage;
  bool _fileError = false;

  @override
  void initState() {
    super.initState();
    _session = VaultSession(
      widget.store ?? VaultStorageService().primaryStore(),
      inactivity: widget.inactivity,
    );
    _session.addListener(_onSessionChanged);
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onKey);
    didChangeAppLifecycleState(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.detached,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      _clearInputs();
      _importSource = null;
      _export = false;
      _fileMessage = null;
      _fileError = false;
    }
    _session.setForeground(foreground);
  }

  void _onSessionChanged() {
    if (_session.snapshot == null && _export) {
      _clearInputs();
      _export = false;
      _fileMessage = null;
      _fileError = false;
    }
    final mode = _session.mode;
    if ((mode != null && mode != VaultAccessMode.create) ||
        _session.snapshot != null) {
      _importSource = null;
    }
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) _session.activity();
    return false;
  }

  void _clearInputs() {
    _password.clear();
    _confirmation.clear();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _submit(VaultAccessMode mode) {
    if (_session.busy ||
        _picking ||
        !_session.foreground ||
        _session.mode != mode) {
      return;
    }
    final password = _password.text;
    final confirmation = _confirmation.text;
    final backup = _importSource;
    if (backup != null) {
      unawaited(_session.importBackup(backup, password));
    } else {
      unawaited(_session.submit(password, confirmation: confirmation));
    }
    // Synchronous validation reports an error without starting an operation.
    // Leave obscured inputs in place so a typo can be corrected; accepted
    // requests still clear them before authentication completes.
    if (_session.busy) _clearInputs();
  }

  Future<void> _pickBackup() async {
    if (_picking || _session.busy || _session.mode != VaultAccessMode.create) {
      return;
    }
    _clearInputs();
    _session.clearError();
    setState(() {
      _picking = true;
      _fileMessage = null;
      _fileError = false;
    });
    File? chosen;
    try {
      chosen = await widget.backupPicker.pickBackup();
    } on Exception {
      if (mounted) {
        _fileMessage = 'The backup file could not be selected.';
        _fileError = true;
      }
    } finally {
      if (mounted) {
        // Some native selectors take the app out of the foreground. Carry back
        // only the picked path, never the access form or a passphrase.
        setState(() {
          _importSource = chosen;
          _picking = false;
        });
      }
    }
  }

  void _startExport() {
    if (!_session.foreground || _session.snapshot == null || _picking) return;
    _clearInputs();
    _session.clearError();
    setState(() {
      _fileMessage = null;
      _fileError = false;
      _export = true;
    });
  }

  void _cancelExport() {
    _clearInputs();
    _session.clearError();
    setState(() => _export = false);
  }

  Future<void> _saveBackup() async {
    if (!_export || !_session.foreground || _session.busy || _picking) return;
    final preparation = _session.prepareBackup(_password.text);
    if (_session.busy) _clearInputs();
    final encrypted = await preparation;
    if (!mounted || encrypted == null || !_session.foreground || !_export) {
      return;
    }
    setState(() {
      _export = false;
      _picking = true;
    });
    String? outcome;
    var failed = false;
    try {
      if (await widget.backupPicker.saveBackup(encrypted)) {
        outcome = 'Backup exported. Keep it and its passphrase somewhere safe.';
      }
    } on Exception {
      failed = true;
      outcome =
          'The backup could not be saved. Choose a writable location and try again.';
    } finally {
      if (mounted) {
        setState(() {
          _fileMessage = outcome;
          _fileError = failed;
          _picking = false;
        });
      }
    }
  }

  void _check() {
    _clearInputs();
    setState(() {
      _importSource = null;
      _fileMessage = null;
      _fileError = false;
    });
    unawaited(_session.check());
  }

  void _cancelImport() {
    _clearInputs();
    _session.clearError();
    setState(() => _importSource = null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _session.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        if (_session.foreground && _session.snapshot != null) {
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _session.activity(),
            onPointerMove: (_) => _session.activity(),
            onPointerSignal: (_) => _session.activity(),
            onPointerPanZoomUpdate: (_) => _session.activity(),
            child: _export
                ? _accessScaffold(_buildExport(context), onLock: _session.lock)
                : DashboardPage(
                    onLock: _session.lock,
                    onActivity: _session.activity,
                    onBackup: _picking ? null : _startExport,
                    backupMessage: _fileMessage,
                    backupError: _fileError,
                  ),
          );
        }
        return _accessScaffold(_buildAccess(context));
      },
    );
  }

  Widget _accessScaffold(List<Widget> body, {VoidCallback? onLock}) => Scaffold(
    appBar: AppBar(
      toolbarHeight: 70,
      titleSpacing: 26,
      title: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_outlined, size: 23, color: VaultPalette.accent),
          SizedBox(width: 10),
          Text(
            'Pluto Vault',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 18,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
      actions: [
        if (onLock != null)
          IconButton(
            onPressed: onLock,
            tooltip: 'Lock vault',
            icon: const Icon(Icons.lock_outline),
          ),
        const SizedBox(width: 12),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (_session.foreground)
            if ((_session.error ?? (_fileError ? _fileMessage : null))
                case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 490),
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: VaultPalette.errorSoft,
                        border: Border.all(color: VaultPalette.error),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: VaultPalette.error,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              error,
                              style: const TextStyle(
                                color: VaultPalette.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 490),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: body,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _buildExport(BuildContext context) => [
    _accessCard(
      context,
      icon: Icons.file_upload_outlined,
      eyebrow: 'BACKUP',
      title: 'Export encrypted backup',
      description:
          'Confirm your current vault passphrase. You will need the same passphrase '
          'to import this backup. Choose a local destination to keep it offline.',
      children: [
        _passphraseField(
          controller: _password,
          label: 'Vault passphrase',
          onDone: _saveBackup,
        ),
        _feedback(),
        FilledButton(
          onPressed: _session.busy ? null : _saveBackup,
          child: const Text('Choose backup destination'),
        ),
      ],
    ),
    const SizedBox(height: 14),
    TextButton(
      onPressed: _session.busy ? null : _cancelExport,
      child: const Text('Cancel'),
    ),
  ];

  Widget _accessCard(
    BuildContext context, {
    required IconData icon,
    required String eyebrow,
    required String title,
    required String description,
    List<Widget> children = const [],
    bool caution = false,
  }) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: VaultPalette.border),
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [
        BoxShadow(
          color: Color(0x12003366),
          blurRadius: 26,
          offset: Offset(0, 10),
        ),
      ],
    ),
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).height < 680 ? 20 : 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: caution
                  ? VaultPalette.warningSoft
                  : VaultPalette.accentSoft,
              borderRadius: BorderRadius.circular(17),
            ),
            child: Icon(
              icon,
              color: caution ? VaultPalette.warning : VaultPalette.accent,
              size: 26,
            ),
          ),
        ),
        const SizedBox(height: 25),
        Text(
          eyebrow,
          style: const TextStyle(
            color: VaultPalette.accent,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
          ),
        ),
        const SizedBox(height: 8),
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        Text(description, style: Theme.of(context).textTheme.bodyLarge),
        if (children.isNotEmpty) ...[const SizedBox(height: 26), ...children],
      ],
    ),
  );

  List<Widget> _buildAccess(BuildContext context) {
    if (!_session.foreground) {
      return [
        _accessCard(
          context,
          icon: Icons.lock_outline,
          eyebrow: 'PROTECTED',
          title: 'Vault locked',
          description:
              'Your private data is hidden while the app is in the background.',
        ),
      ];
    }
    final mode = _session.mode;
    if (mode == null) {
      return [
        _accessCard(
          context,
          icon: Icons.shield_outlined,
          eyebrow: 'SECURE ACCESS',
          title: 'Checking vault',
          description:
              'Looking for your local vault without changing any files.',
          children: const [
            LinearProgressIndicator(),
            SizedBox(height: 10),
            Text('Checking vault…'),
          ],
        ),
      ];
    }
    if (mode == VaultAccessMode.blocked) {
      final (title, details) = _blockedMessage();
      return [
        _accessCard(
          context,
          icon: Icons.shield_outlined,
          eyebrow: 'FILE PROTECTED',
          title: title,
          description: details,
          caution: true,
          children: [
            _feedback(),
            OutlinedButton(onPressed: _check, child: const Text('Check again')),
          ],
        ),
      ];
    }
    final importing = mode == VaultAccessMode.create && _importSource != null;
    final (title, instructions) = importing
        ? (
            'Import encrypted backup',
            'Enter the passphrase for ${_importSource!.uri.pathSegments.last}. '
                'Import creates a new local vault and leaves the selected file unchanged.',
          )
        : switch (mode) {
            VaultAccessMode.create => (
              'Create vault',
              'No local vault was found. Choose a passphrase of 15–128 characters. '
                  'Keep it somewhere safe; Pluto Vault cannot reset it.',
            ),
            VaultAccessMode.restore => (
              'Restore previous copy',
              'The main vault is missing. Restore the previous saved copy with its '
                  'passphrase. It may not contain your latest changes.',
            ),
            _ => (
              'Unlock vault',
              'Enter your passphrase to open your local vault.',
            ),
          };
    final creating = !importing && mode == VaultAccessMode.create;
    final disabled = _session.busy || _picking;
    return [
      _accessCard(
        context,
        icon: switch (mode) {
          VaultAccessMode.create =>
            importing
                ? Icons.file_download_outlined
                : Icons.add_moderator_outlined,
          VaultAccessMode.restore => Icons.history_outlined,
          _ => Icons.lock_open_outlined,
        },
        eyebrow: switch (mode) {
          VaultAccessMode.create =>
            importing ? 'PORTABLE BACKUP' : 'GET STARTED',
          VaultAccessMode.restore => 'RECOVERY',
          _ => 'WELCOME BACK',
        },
        title: title,
        description: instructions,
        children: [
          _passphraseField(
            controller: _password,
            label: 'Vault passphrase',
            next: creating,
            onDone: () => _submit(mode),
          ),
          if (creating) ...[
            const SizedBox(height: 12),
            _passphraseField(
              controller: _confirmation,
              label: 'Confirm passphrase',
              onDone: () => _submit(mode),
            ),
          ],
          _feedback(),
          FilledButton(
            onPressed: disabled ? null : () => _submit(mode),
            child: Text(title),
          ),
        ],
      ),
      if (creating) ...[
        const SizedBox(height: 22),
        _secondaryOption(
          context,
          icon: Icons.file_download_outlined,
          title: 'Already have a backup?',
          subtitle: 'Choose encrypted backup',
          onTap: disabled ? null : _pickBackup,
        ),
      ],
      if (importing) ...[
        const SizedBox(height: 14),
        TextButton(
          onPressed: disabled ? null : _cancelImport,
          child: const Text('Cancel import'),
        ),
      ],
      const SizedBox(height: 18),
      Center(
        child: TextButton.icon(
          onPressed: disabled ? null : _check,
          icon: const Icon(Icons.refresh, size: 17),
          label: const Text('Check again'),
        ),
      ),
      if (!_fileError)
        if (_fileMessage case final message?)
          Semantics(liveRegion: true, child: Text(message)),
    ];
  }

  Widget _secondaryOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
        decoration: BoxDecoration(
          border: Border.all(color: VaultPalette.border),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(icon, color: VaultPalette.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios,
              size: 15,
              color: VaultPalette.muted,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _passphraseField({
    required TextEditingController controller,
    required String label,
    required VoidCallback onDone,
    bool next = false,
  }) => TextField(
    controller: controller,
    enabled: !_session.busy && !_picking,
    obscureText: true,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    keyboardType: TextInputType.visiblePassword,
    textInputAction: next ? TextInputAction.next : TextInputAction.done,
    onChanged: (_) => _session.clearError(),
    onSubmitted: next ? null : (_) => onDone(),
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: const Icon(Icons.key_outlined, size: 20),
    ),
  );

  Widget _feedback() => _session.busy
      ? const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: LinearProgressIndicator(semanticsLabel: 'Opening vault'),
        )
      : const SizedBox(height: 26);

  (String, String) _blockedMessage() {
    final subject = _session.blockedPrevious
        ? 'Previous vault copy'
        : 'Local vault';
    return switch (_session.blockedReason) {
      VaultInspection.legacyPlaintext ||
      VaultInspection.legacyBase64 ||
      VaultInspection.legacyCbc => (
        'Legacy vault detected',
        'Keep the original file. The separate legacy recovery tool can make an '
            'encrypted copy. This app will not migrate or replace it.',
      ),
      VaultInspection.backupEnvelope => (
        'Portable backup detected',
        'A portable backup is not a local vault. Keep the file; the app will not '
            'replace it. Use the import option only when both local vault paths are empty.',
      ),
      VaultInspection.encryptedEnvelope => (
        'Recovery export detected',
        'A recovery export cannot be opened as the local vault. Keep the file; '
            'the app will not replace it.',
      ),
      VaultInspection.malformed => (
        '$subject is malformed',
        'Keep the existing file. The app will not replace it or fall back to another copy.',
      ),
      VaultInspection.unsupported => (
        '$subject is unsupported',
        'Keep the existing file. The app will not replace it or fall back to another copy.',
      ),
      VaultInspection.tooLarge => (
        '$subject exceeds the size limit',
        'Keep the existing file. The app will not replace it.',
      ),
      _ => (
        '$subject could not be opened',
        'Check that the vault is available. The app will not replace an existing file.',
      ),
    };
  }
}
