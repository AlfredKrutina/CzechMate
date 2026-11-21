import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/models/coach_ai_provider.dart';
import '../../core/services/coach_ai_completion_service.dart';
import '../../l10n/app_localizations.dart';

/// Presets for Google AI Studio (`generativelanguage.googleapis.com`).
const _kGemmaPresetModels = [
  'gemini-2.5-flash',
  'gemini-2.5-flash-lite',
  'gemma-2-9b-it',
  'gemma-2-27b-it',
  'gemma-3-27b-it',
];

/// Coaches ai nav subtitle.
///
/// Takes [l10n], [chain]. Returns `String`. Returns immediately when
/// `chain.isEmpty`.
String coachAiNavSubtitle(
    AppLocalizations l10n, List<CoachAiProviderId> chain) {
  if (chain.isEmpty) return l10n.settingsCoachSubtitleOfflineTips;
  return chain.map((e) => e.shortLabel).join(', ');
}

/// Coach / AI credentials and provider priority — full-screen settings route.
class CoachAiSettingsScreen extends ConsumerStatefulWidget {
  /// Creates a `CoachAiSettingsScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const CoachAiSettingsScreen({super.key});

  /// Creates the mutable state paired with this widget.
  ///
  /// Returns `ConsumerState<CoachAiSettingsScreen>`.
  @override
  ConsumerState<CoachAiSettingsScreen> createState() =>
      _CoachAiSettingsScreenState();
}

class _CoachAiSettingsScreenState extends ConsumerState<CoachAiSettingsScreen> {
  late final TextEditingController _coachKey;
  late final TextEditingController _coachGeminiKey;
  late final TextEditingController _coachGemmaModelCustom;
  late final TextEditingController _coachOpenAiModel;
  late final TextEditingController _coachGroqKey;
  late final TextEditingController _coachGroqModel;
  late final TextEditingController _coachXaiKey;
  late final TextEditingController _coachXaiModel;
  late final TextEditingController _coachOllamaBase;
  late final TextEditingController _coachOllamaModel;
  late final TextEditingController _coachAzureBase;
  late final TextEditingController _coachAzureKey;
  late final TextEditingController _coachAzureDeployment;
  late final TextEditingController _coachAzureApiVersion;
  List<CoachAiProviderId> _coachPriority = [];
  bool _showBackups = false;
  String _gemmaPresetChoice = _kGemmaPresetModels.first;
  List<String> _azureModelIds = const [];
  bool _azureModelsLoading = false;
  String? _azureModelsError;
  bool _azureForceCustom = false;
  String? _azureFetchedFingerprint;
  Timer? _azureFetchDebounce;
  int _azureFetchGen = 0;

  @override
  void initState() {
    super.initState();
    final p = ref.read(prefsRepositoryProvider);
    _coachKey = TextEditingController(text: p.coachApiKey ?? '');
    _coachGeminiKey = TextEditingController(text: p.coachGeminiApiKey ?? '');
    _coachPriority = List<CoachAiProviderId>.from(p.coachAiPriority);
    _coachOpenAiModel = TextEditingController(text: p.coachOpenAiModel);
    _coachGroqKey = TextEditingController(text: p.coachGroqApiKey ?? '');
    _coachGroqModel = TextEditingController(text: p.coachGroqModel);
    _coachXaiKey = TextEditingController(text: p.coachXaiApiKey ?? '');
    _coachXaiModel = TextEditingController(text: p.coachXaiModel);
    _coachOllamaBase = TextEditingController(text: p.coachOllamaBaseUrl);
    _coachOllamaModel = TextEditingController(text: p.coachOllamaModel);
    _coachAzureBase = TextEditingController(text: p.coachAzureFoundryBaseUrl);
    _coachAzureKey = TextEditingController(text: p.coachAzureFoundryApiKey ?? '');
    _coachAzureDeployment =
        TextEditingController(text: p.coachAzureFoundryDeployment);
    _coachAzureApiVersion =
        TextEditingController(text: p.coachAzureFoundryApiVersion);
    _coachAzureBase.addListener(_scheduleAzureModelLoad);
    _coachAzureKey.addListener(_scheduleAzureModelLoad);
    _coachAzureApiVersion.addListener(_scheduleAzureModelLoad);
    final savedModel = p.coachGemmaModelId;
    if (_kGemmaPresetModels.contains(savedModel)) {
      _gemmaPresetChoice = savedModel;
      _coachGemmaModelCustom = TextEditingController(text: savedModel);
    } else {
      _gemmaPresetChoice = '__custom__';
      _coachGemmaModelCustom = TextEditingController(text: savedModel);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadAzureModels();
    });
  }

  @override
  void dispose() {
    _coachKey.dispose();
    _coachGeminiKey.dispose();
    _coachGemmaModelCustom.dispose();
    _coachOpenAiModel.dispose();
    _coachGroqKey.dispose();
    _coachGroqModel.dispose();
    _coachXaiKey.dispose();
    _coachXaiModel.dispose();
    _coachOllamaBase.dispose();
    _coachOllamaModel.dispose();
    _azureFetchDebounce?.cancel();
    _coachAzureBase.removeListener(_scheduleAzureModelLoad);
    _coachAzureKey.removeListener(_scheduleAzureModelLoad);
    _coachAzureApiVersion.removeListener(_scheduleAzureModelLoad);
    _coachAzureBase.dispose();
    _coachAzureKey.dispose();
    _coachAzureDeployment.dispose();
    _coachAzureApiVersion.dispose();
    super.dispose();
  }

  void _scheduleAzureModelLoad() {
    _azureFetchDebounce?.cancel();
    _azureFetchDebounce = Timer(const Duration(milliseconds: 800), () {
      if (mounted) _loadAzureModels();
    });
  }

  Future<void> _loadAzureModels({bool force = false}) async {
    final base = _coachAzureBase.text.trim();
    final key = _coachAzureKey.text.trim();
    final ver = _coachAzureApiVersion.text.trim();
    if (base.isEmpty || key.isEmpty) {
      _azureFetchDebounce?.cancel();
      if (!mounted) return;
      setState(() {
        _azureModelIds = const [];
        _azureModelsLoading = false;
        _azureModelsError = null;
        _azureFetchedFingerprint = null;
      });
      return;
    }
    final fingerprint = '$base\n$key\n$ver';
    if (!force &&
        fingerprint == _azureFetchedFingerprint &&
        _azureModelsError == null) {
      return;
    }
    final gen = ++_azureFetchGen;
    setState(() {
      _azureModelsLoading = true;
      _azureModelsError = null;
    });
    try {
      final ids = await CoachAiCompletionService.listAzureFoundryModels(
        baseUrl: base,
        apiKey: key,
        apiVersion: ver,
      );
      if (!mounted || gen != _azureFetchGen) return;
      final current = _coachAzureDeployment.text.trim();
      setState(() {
        _azureModelIds = ids;
        _azureModelsLoading = false;
        _azureFetchedFingerprint = fingerprint;
        if (current.isNotEmpty && !ids.contains(current)) {
          _azureForceCustom = true;
        } else if (ids.contains(current)) {
          _azureForceCustom = false;
        }
      });
    } catch (e) {
      if (!mounted || gen != _azureFetchGen) return;
      setState(() {
        _azureModelIds = const [];
        _azureModelsLoading = false;
        _azureModelsError = _shortAzureModelError(e);
        _azureFetchedFingerprint = null;
      });
    }
  }

  String _shortAzureModelError(Object error) {
    var text = error.toString().replaceFirst(RegExp(r'^CoachLlmException(\(\d+\))?:\s*'), '');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.length > 160) text = '${text.substring(0, 160)}…';
    return text.isEmpty ? error.toString() : text;
  }

  Future<void> _openCoachDocUrl(Uri uri) async {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _resolvedGemmaModelId() {
    if (_gemmaPresetChoice != '__custom__') return _gemmaPresetChoice;
    return _coachGemmaModelCustom.text.trim();
  }

  Widget _azureModelPicker(AppLocalizations l10n) {
    final ids = _azureModelIds;
    final current = _coachAzureDeployment.text.trim();
    final showDropdown = ids.isNotEmpty;
    final dropdownValue = !showDropdown
        ? null
        : (_azureForceCustom || (current.isNotEmpty && !ids.contains(current))
            ? '__custom__'
            : (current.isEmpty ? null : current));
    final showCustomField = !showDropdown || dropdownValue == '__custom__';
    String? helper;
    if (_azureModelsLoading && !showDropdown) {
      helper = l10n.settingsCoachAzureFoundryModelsLoading;
    } else if (_azureModelsError != null && showCustomField) {
      helper = l10n.settingsCoachAzureFoundryModelsFailed(_azureModelsError!);
    } else if (!showDropdown &&
        _azureFetchedFingerprint != null &&
        !_azureModelsLoading) {
      helper = l10n.settingsCoachAzureFoundryModelsEmpty;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _coachFieldLabel(
                context,
                l10n.settingsCoachAzureFoundryDeploymentLabel,
              ),
            ),
            IconButton(
              tooltip: l10n.settingsCoachAzureFoundryModelsRefresh,
              onPressed: _azureModelsLoading ? null : () => _loadAzureModels(force: true),
              icon: _azureModelsLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
            ),
          ],
        ),
        if (showDropdown)
          DropdownButtonFormField<String>(
            key: ValueKey('${ids.join('|')}|$dropdownValue'),
            isExpanded: true,
            initialValue: dropdownValue,
            hint: Text(l10n.settingsCoachAzureFoundryModelsPickHint),
            decoration: _coachOutlineDecoration(),
            items: [
              for (final id in ids)
                DropdownMenuItem(
                  value: id,
                  child: Text(id, overflow: TextOverflow.ellipsis),
                ),
              DropdownMenuItem(
                value: '__custom__',
                child: Text(l10n.settingsCoachCustomModel),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                if (value == '__custom__') {
                  _azureForceCustom = true;
                } else {
                  _azureForceCustom = false;
                  _coachAzureDeployment.text = value;
                }
              });
            },
          ),
        if (showCustomField) ...[
          if (showDropdown) const SizedBox(height: 12),
          TextField(
            controller: _coachAzureDeployment,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachAzureFoundryDeploymentHint,
              helperText: helper,
            ),
            autocorrect: false,
          ),
        ],
      ],
    );
  }

  Widget _coachFieldLabel(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  InputDecoration _coachOutlineDecoration({
    String? hintText,
    String? helperText,
  }) {
    return InputDecoration(
      hintText: hintText,
      helperText: helperText,
      border: const OutlineInputBorder(),
      filled: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      helperMaxLines: 4,
    );
  }

  Widget _coachExpansionFields(List<Widget> fields) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < fields.length; i++) ...[
            if (i > 0) const SizedBox(height: 18),
            fields[i],
          ],
        ],
      ),
    );
  }

  void _selectActive(String storage) {
    setState(() {
      if (storage.isEmpty) {
        _coachPriority = [];
        return;
      }
      final id = CoachAiProviderId.tryParse(storage);
      if (id == null) return;
      final rest = [for (final provider in _coachPriority) if (provider != id) provider];
      _coachPriority = [id, ...rest];
    });
  }

  Future<void> _addBackup(AppLocalizations l10n) async {
    if (_coachPriority.length > 1) {
      setState(() => _showBackups = true);
    }
    final available = [
      for (final id in CoachAiProviderId.values)
        if (!_coachPriority.contains(id)) id,
    ];
    if (available.isEmpty || !mounted) return;
    final picked = await showDialog<CoachAiProviderId>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.settingsCoachAddBackup),
        children: [
          for (final id in available)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(id.shortLabel),
              ),
            ),
        ],
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (_coachPriority.isEmpty) {
        _coachPriority = [picked];
      } else {
        _coachPriority = [..._coachPriority, picked];
        _showBackups = true;
      }
    });
  }

  List<Widget> _fieldsFor(AppLocalizations l10n, CoachAiProviderId id) {
    switch (id) {
      case CoachAiProviderId.openai:
        return [
          TextField(
            controller: _coachKey,
            decoration: _coachOutlineDecoration().copyWith(
              labelText: l10n.settingsCoachOpenAiFieldLabel,
              hintText: l10n.settingsCoachOpenAiKeyHint,
              suffixIcon: IconButton(
                tooltip: l10n.settingsCoachOpenAiKeyTooltip,
                icon: const Icon(Icons.help_outline),
                onPressed: () => _openCoachDocUrl(
                  Uri.parse('https://platform.openai.com/api-keys'),
                ),
              ),
            ),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          _coachFieldLabel(context, l10n.settingsCoachModelIdLabel),
          TextField(
            controller: _coachOpenAiModel,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachOpenAiModelHint,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(l10n.settingsCoachOpenAiKeysButton),
              onPressed: () => _openCoachDocUrl(
                Uri.parse('https://platform.openai.com/api-keys'),
              ),
            ),
          ),
        ];
      case CoachAiProviderId.azureFoundry:
        return [
          _coachFieldLabel(context, l10n.settingsCoachBaseUrlLabel),
          TextField(
            controller: _coachAzureBase,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachAzureFoundryBaseHint,
              helperText: l10n.settingsCoachAzureFoundryBaseHelper,
            ),
            keyboardType: TextInputType.url,
            autocorrect: false,
          ),
          _coachFieldLabel(context, l10n.settingsCoachApiKeyLabel),
          TextField(
            controller: _coachAzureKey,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachAzureFoundryKeyHint,
            ),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          _azureModelPicker(l10n),
          _coachFieldLabel(
            context,
            l10n.settingsCoachAzureFoundryApiVersionLabel,
          ),
          TextField(
            controller: _coachAzureApiVersion,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachAzureFoundryApiVersionHint,
            ),
            autocorrect: false,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(l10n.settingsCoachAzureFoundryDocsButton),
              onPressed: () => _openCoachDocUrl(
                Uri.parse(
                  'https://learn.microsoft.com/azure/ai-foundry/openai/latest',
                ),
              ),
            ),
          ),
        ];
      case CoachAiProviderId.googleGemini:
        return [
          _coachFieldLabel(context, l10n.settingsCoachApiKeyLabel),
          TextField(
            controller: _coachGeminiKey,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachPasteGoogleKeyHint,
              helperText: l10n.settingsCoachGoogleKeyHelper,
            ),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          _coachFieldLabel(context, l10n.settingsCoachModelIdLabel),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _gemmaPresetChoice == '__custom__'
                ? '__custom__'
                : (_kGemmaPresetModels.contains(_gemmaPresetChoice)
                    ? _gemmaPresetChoice
                    : '__custom__'),
            decoration: _coachOutlineDecoration(),
            items: [
              ..._kGemmaPresetModels.map(
                (model) => DropdownMenuItem(value: model, child: Text(model)),
              ),
              DropdownMenuItem(
                value: '__custom__',
                child: Text(l10n.settingsCoachCustomModel),
              ),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _gemmaPresetChoice = v;
                if (v != '__custom__') {
                  _coachGemmaModelCustom.text = v;
                }
              });
            },
          ),
          if (_gemmaPresetChoice == '__custom__') ...[
            _coachFieldLabel(context, l10n.settingsCoachCustomModelId),
            TextField(
              controller: _coachGemmaModelCustom,
              decoration: _coachOutlineDecoration(
                hintText: l10n.settingsCoachCustomModelHint,
              ),
            ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(l10n.settingsCoachGoogleKeyButton),
              onPressed: () => _openCoachDocUrl(
                Uri.parse('https://aistudio.google.com/app/apikey'),
              ),
            ),
          ),
        ];
      case CoachAiProviderId.groq:
        return [
          _coachFieldLabel(context, l10n.settingsCoachApiKeyLabel),
          TextField(
            controller: _coachGroqKey,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachGroqKeyHint,
            ),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          _coachFieldLabel(context, l10n.settingsCoachModelIdLabel),
          TextField(
            controller: _coachGroqModel,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachGroqModelHint,
              helperText: l10n.settingsCoachGroqModelHelper,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(l10n.settingsCoachGroqConsoleButton),
              onPressed: () => _openCoachDocUrl(
                Uri.parse('https://console.groq.com/keys'),
              ),
            ),
          ),
        ];
      case CoachAiProviderId.xaiGrok:
        return [
          _coachFieldLabel(context, l10n.settingsCoachApiKeyLabel),
          TextField(
            controller: _coachXaiKey,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachXaiKeyHint,
            ),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          _coachFieldLabel(context, l10n.settingsCoachModelIdLabel),
          TextField(
            controller: _coachXaiModel,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachXaiModelHint,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(l10n.settingsCoachXaiConsoleButton),
              onPressed: () => _openCoachDocUrl(
                Uri.parse('https://console.x.ai/'),
              ),
            ),
          ),
        ];
      case CoachAiProviderId.ollama:
        return [
          _coachFieldLabel(context, l10n.settingsCoachOpenAiBaseLabel),
          TextField(
            controller: _coachOllamaBase,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachOllamaBaseHint,
              helperText: l10n.settingsCoachOllamaUrlHelper,
            ),
            keyboardType: TextInputType.url,
            autocorrect: false,
          ),
          _coachFieldLabel(context, l10n.settingsCoachModelNameLabel),
          TextField(
            controller: _coachOllamaModel,
            decoration: _coachOutlineDecoration(
              hintText: l10n.settingsCoachOllamaModelHint,
            ),
            autocorrect: false,
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(prefsRepositoryProvider);
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsCoachAiTitle)),
      body: desktopSettingsDetailBody(
        FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Text(
                l10n.settingsCoachActiveProvider,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(
                  'coach-active-${_coachPriority.isEmpty ? '' : _coachPriority.first.storageValue}',
                ),
                isExpanded: true,
                initialValue: _coachPriority.isEmpty
                    ? ''
                    : _coachPriority.first.storageValue,
                decoration: _coachOutlineDecoration(),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(l10n.settingsCoachOfflineOnly),
                  ),
                  for (final id in CoachAiProviderId.values)
                    DropdownMenuItem(
                      value: id.storageValue,
                      child: Text(id.shortLabel),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  _selectActive(value);
                },
              ),
              const SizedBox(height: 8),
              if (_coachPriority.isEmpty)
                Text(
                  l10n.settingsCoachNoCloudProviders,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                )
              else ...[
                Text(
                  l10n.settingsCoachCredentialsHeader,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                _coachExpansionFields(
                  _fieldsFor(l10n, _coachPriority.first),
                ),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _addBackup(l10n),
                  icon: const Icon(Icons.add),
                  label: Text(l10n.settingsCoachAddBackup),
                ),
              ),
              if (_showBackups)
                for (var i = 1; i < _coachPriority.length; i++) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _coachPriority[i].shortLabel,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.settingsCoachRemoveFromChain,
                        icon: const Icon(Icons.close),
                        onPressed: () =>
                            setState(() => _coachPriority.removeAt(i)),
                      ),
                    ],
                  ),
                  _coachExpansionFields(_fieldsFor(l10n, _coachPriority[i])),
                ],
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () async {
                  await prefs.setCoachAiPriority(_coachPriority);
                  await prefs.syncCoachLlmBackendFromPriority();
                  await prefs.setCoachApiKey(_coachKey.text.trim());
                  await prefs.setCoachGeminiApiKey(_coachGeminiKey.text.trim());
                  await prefs
                      .setCoachOpenAiModel(_coachOpenAiModel.text.trim());
                  await prefs.setCoachGroqApiKey(_coachGroqKey.text.trim());
                  await prefs.setCoachGroqModel(_coachGroqModel.text.trim());
                  await prefs.setCoachXaiApiKey(_coachXaiKey.text.trim());
                  await prefs.setCoachXaiModel(_coachXaiModel.text.trim());
                  await prefs
                      .setCoachOllamaBaseUrl(_coachOllamaBase.text.trim());
                  await prefs
                      .setCoachOllamaModel(_coachOllamaModel.text.trim());
                  await prefs
                      .setCoachAzureFoundryBaseUrl(_coachAzureBase.text.trim());
                  await prefs
                      .setCoachAzureFoundryApiKey(_coachAzureKey.text.trim());
                  await prefs.setCoachAzureFoundryDeployment(
                      _coachAzureDeployment.text.trim());
                  await prefs.setCoachAzureFoundryApiVersion(
                      _coachAzureApiVersion.text.trim());
                  final mid = _resolvedGemmaModelId();
                  if (_coachPriority.contains(CoachAiProviderId.googleGemini) &&
                      mid.isEmpty) {
                    if (context.mounted) {
                      showAppSnackBar(
                        context,
                        l10n.settingsCoachEnterGeminiModelSnack,
                      );
                    }
                    return;
                  }
                  if (_coachPriority.contains(CoachAiProviderId.azureFoundry)) {
                    final missingAzure = _coachAzureBase.text.trim().isEmpty ||
                        _coachAzureKey.text.trim().isEmpty ||
                        _coachAzureDeployment.text.trim().isEmpty;
                    // Allow empty Settings when .env already supplies values.
                    final envOk = (prefs.coachAzureFoundryBaseUrl.isNotEmpty &&
                        (prefs.coachAzureFoundryApiKey ?? '').isNotEmpty &&
                        prefs.coachAzureFoundryDeployment.isNotEmpty);
                    if (missingAzure && !envOk) {
                      if (context.mounted) {
                        showAppSnackBar(
                          context,
                          l10n.settingsCoachEnterAzureFoundrySnack,
                        );
                      }
                      return;
                    }
                  }
                  if (mid.isNotEmpty) {
                    await prefs.setCoachGemmaModelId(mid);
                  }
                  ref.invalidate(prefsRepositoryProvider);
                  if (context.mounted) {
                    showAppSnackBar(context, l10n.settingsCoachSavedSnack);
                  }
                },
                child: Text(l10n.settingsCoachSaveButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
