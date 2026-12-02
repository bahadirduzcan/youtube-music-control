import 'dart:io';

import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/music_api_service.dart';
import '../../data/services/settings_service.dart';
import '../../data/services/widget_sync_service.dart';
import '../../domain/entities/app_theme.dart';
import '../../domain/entities/connection_config.dart';
import '../../providers/music_providers.dart';
import '../utils/theme_config.dart';
import '../utils/validators.dart';
import '../widgets/network_scanner_sheet.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _authIdController;
  final _customMinutesController = TextEditingController();

  bool _isSaving = false;
  bool _isTesting = false;
  bool _isRefreshingWidget = false;
  bool _hasUserEdited = false;
  ({bool ok, String message})? _testResult;

  @override
  void initState() {
    super.initState();
    final config = ref.read(musicConfigProvider);
    _hostController = TextEditingController(text: config.host);
    _portController = TextEditingController(text: config.port.toString());
    _authIdController = TextEditingController(text: config.authId);
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _authIdController.dispose();
    _customMinutesController.dispose();
    super.dispose();
  }

  Future<void> _testConnection(AppLocalizations l10n) async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final port = int.tryParse(_portController.text.trim());
    if (port == null) return;

    setState(() {
      _isTesting = true;
      _testResult = null;
    });

    final probe = MusicApiService(
      host: _hostController.text.trim(),
      port: port,
      authId: _authIdController.text.trim(),
    );
    try {
      final result = await probe.testConnection();
      if (!mounted) return;
      setState(() {
        _testResult = result.ok
            ? (
                ok: true,
                message: l10n.connectionSuccess(result.latencyMs ?? 0),
              )
            : (
                ok: false,
                message: l10n.connectionFailed,
              );
      });
    } finally {
      probe.dispose();
      if (mounted) {
        setState(() => _isTesting = false);
      }
    }
  }

  Future<void> _saveSettings(ThemeConfig theme, AppLocalizations l10n) async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final port = int.tryParse(_portController.text.trim());
      if (port == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            theme.buildSnackBar(
              message: l10n.invalidPort,
              icon: Icons.error_outline_rounded,
              isError: true,
            ),
          );
        }
        return;
      }

      final newConfig = ConnectionConfig(
        host: _hostController.text.trim(),
        port: port,
        authId: _authIdController.text.trim(),
      );

      await saveAndApplyConnectionConfigFromWidget(ref, newConfig);
      ref.read(discoveryProvider.notifier).resetAutoAttempt();

      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        Navigator.pop(context);
        messenger.showSnackBar(
          theme.buildSnackBar(
            message: l10n.settingsSaved,
            icon: Icons.check_circle_rounded,
            isSuccess: true,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          theme.buildSnackBar(
            message: e.toString(),
            icon: Icons.error_outline_rounded,
            isError: true,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  String _themeLabel(AppTheme appTheme, AppLocalizations l10n) {
    switch (appTheme) {
      case AppTheme.light:
        return l10n.themeLight;
      case AppTheme.dark:
        return l10n.themeDark;
      case AppTheme.cosmic:
        return l10n.themeCosmic;
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTheme = ref.watch(themeProvider);
    final theme = ThemeConfig(currentTheme);
    final l10n = AppLocalizations.of(context)!;

    ref.listen<({String host, int port, String authId})>(
      musicConfigProvider,
      (_, next) {
        if (!_hasUserEdited) {
          if (_hostController.text != next.host) {
            _hostController.text = next.host;
          }
          final portText = next.port.toString();
          if (_portController.text != portText) {
            _portController.text = portText;
          }
          if (_authIdController.text != next.authId) {
            _authIdController.text = next.authId;
          }
        }
      },
    );

    final parsedExtraPort = int.tryParse(_portController.text.trim());

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: theme.backgroundGradient,
            stops: const [0.0, 0.35, 0.7, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildAppBar(theme, l10n),
              Expanded(
                child: Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    children: [
                      // 1. LAN Auto-Discovery Card
                      _SectionCard(
                        theme: theme,
                        icon: Icons.radar_rounded,
                        title: l10n.networkScannerTitle,
                        subtitle: l10n.networkScannerSubtitle,
                        child: NetworkDiscoveryPanel(
                          theme: theme,
                          extraPort: parsedExtraPort,
                          onServerConnected: (server) {
                            _hostController.text = server.host;
                            _portController.text = server.port.toString();
                            setState(() {
                              _hasUserEdited = false;
                              _testResult = null;
                            });
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                theme.buildSnackBar(
                                  message: l10n.connectedTo(server.address),
                                  icon: Icons.check_circle_rounded,
                                  isSuccess: true,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2. Manual Connection Configuration Card
                      _SectionCard(
                        theme: theme,
                        icon: Icons.dns_rounded,
                        title: l10n.connectionSection,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildField(
                              controller: _hostController,
                              label: l10n.host,
                              hint: ConnectionConfig.defaultHost,
                              icon: Icons.computer_rounded,
                              validator: (v) =>
                                  ConnectionValidators.validateHost(v, l10n),
                              theme: theme,
                            ),
                            const SizedBox(height: 14),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: _buildField(
                                    controller: _portController,
                                    label: l10n.port,
                                    hint:
                                        ConnectionConfig.defaultPort.toString(),
                                    icon: Icons.settings_ethernet_rounded,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    validator: (v) =>
                                        ConnectionValidators.validatePort(
                                            v, l10n),
                                    theme: theme,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 3,
                                  child: _buildField(
                                    controller: _authIdController,
                                    label: l10n.authId,
                                    hint: ConnectionConfig.defaultAuthId,
                                    icon: Icons.key_rounded,
                                    validator: (v) =>
                                        ConnectionValidators.validateAuthId(
                                            v, l10n),
                                    theme: theme,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              l10n.customPortHint,
                              style: theme.bodyStyle(
                                fontSize: 12,
                                color: theme.textSecondaryColor,
                              ),
                            ),
                            if (_testResult != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: (_testResult!.ok
                                          ? theme.successColor
                                          : theme.errorColor)
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: (_testResult!.ok
                                            ? theme.successColor
                                            : theme.errorColor)
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _testResult!.ok
                                          ? Icons.check_circle_rounded
                                          : Icons.error_outline_rounded,
                                      size: 18,
                                      color: _testResult!.ok
                                          ? theme.successColor
                                          : theme.errorColor,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _testResult!.message,
                                        style: theme.bodyStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: _testResult!.ok
                                              ? theme.successColor
                                              : theme.errorColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: _isTesting || _isSaving
                                        ? null
                                        : () => _testConnection(l10n),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: theme.textPrimaryColor,
                                      side: BorderSide(
                                          color: theme.cardBorderColor),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    child: _isTesting
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor:
                                                  AlwaysStoppedAnimation(
                                                theme.primaryColor,
                                              ),
                                            ),
                                          )
                                        : Text(
                                            l10n.testConnection,
                                            style: theme.bodyStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton(
                                    onPressed: _isSaving
                                        ? null
                                        : () => _saveSettings(theme, l10n),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: theme.primaryColor,
                                      foregroundColor: theme.onPrimaryColor,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    child: _isSaving
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor:
                                                  AlwaysStoppedAnimation(
                                                theme.onPrimaryColor,
                                              ),
                                            ),
                                          )
                                        : Text(
                                            l10n.saveSettings,
                                            style: theme.bodyStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: theme.onPrimaryColor,
                                            ),
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 3. Appearance (Theme)
                      _SectionCard(
                        theme: theme,
                        icon: Icons.palette_rounded,
                        title: l10n.theme,
                        child: Row(
                          children: AppTheme.values.map((appTheme) {
                            final isSelected = appTheme == currentTheme;
                            final preview = ThemeConfig(appTheme);
                            return Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () async {
                                    HapticFeedback.selectionClick();
                                    ref.read(themeProvider.notifier).state =
                                        appTheme;
                                    try {
                                      final prefs = await ref.read(
                                          sharedPreferencesProvider.future);
                                      await SettingsService(prefs)
                                          .saveTheme(appTheme);
                                    } catch (_) {}
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                      horizontal: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? theme.primaryColor
                                              .withValues(alpha: 0.12)
                                          : theme.inputFillColor,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: isSelected
                                            ? theme.primaryColor
                                            : theme.cardBorderColor,
                                        width: isSelected ? 1.8 : 1,
                                      ),
                                    ),
                                    child: Column(
                                      children: [
                                        Container(
                                          width: 34,
                                          height: 22,
                                          decoration: BoxDecoration(
                                            color:
                                                preview.backgroundGradient.first,
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            border: Border.all(
                                              color: preview.cardBorderColor,
                                            ),
                                          ),
                                          child: Center(
                                            child: Container(
                                              width: 12,
                                              height: 12,
                                              decoration: BoxDecoration(
                                                color: preview.primaryColor,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          _themeLabel(appTheme, l10n),
                                          style: theme.bodyStyle(
                                            fontSize: 12.5,
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: isSelected
                                                ? theme.primaryColor
                                                : theme.textSecondaryColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 4. Language
                      _buildLanguageCard(theme, l10n),
                      const SizedBox(height: 16),

                      // 5. Sleep Timer
                      _buildSleepTimerCard(theme, l10n),
                      const SizedBox(height: 16),

                      // 6. Android Home Screen Widget
                      if (!kIsWeb && Platform.isAndroid) ...[
                        _buildHomeWidgetCard(theme, l10n),
                        const SizedBox(height: 16),
                      ],

                      // Info tip
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: theme.inputFillColor,
                          border: Border.all(color: theme.cardBorderColor),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: theme.textSecondaryColor,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.infoTip,
                                style: theme.bodyStyle(
                                  fontSize: 12.5,
                                  color: theme.textSecondaryColor,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar(ThemeConfig theme, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 20, 8),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              Icons.arrow_back_rounded,
              color: theme.textPrimaryColor,
            ),
            onPressed: () => Navigator.pop(context),
          ),
          const SizedBox(width: 4),
          Text(
            l10n.settings,
            style: theme.displayStyle(fontSize: 21),
          ),
        ],
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required ThemeConfig theme,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.bodyStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: theme.textSecondaryColor,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          validator: validator,
          onChanged: (_) {
            if (!_hasUserEdited || _testResult != null) {
              setState(() {
                _hasUserEdited = true;
                _testResult = null;
              });
            } else {
              setState(() {});
            }
          },
          style: theme.bodyStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: theme.bodyStyle(
              fontSize: 14,
              color: theme.textSecondaryColor.withValues(alpha: 0.55),
            ),
            prefixIcon: Icon(icon, color: theme.textSecondaryColor, size: 18),
            filled: true,
            fillColor: theme.inputFillColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.cardBorderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.cardBorderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.primaryColor, width: 1.6),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.errorColor, width: 1.3),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.errorColor, width: 1.6),
            ),
            errorStyle: theme.bodyStyle(fontSize: 11.5, color: theme.errorColor),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildLanguageCard(ThemeConfig theme, AppLocalizations l10n) {
    final currentLocale = ref.watch(localeProvider);
    final selectedCode =
        currentLocale?.languageCode ?? Localizations.localeOf(context).languageCode;

    final languages = [
      (code: 'tr', label: l10n.turkish),
      (code: 'en', label: l10n.english),
    ];

    return _SectionCard(
      theme: theme,
      icon: Icons.translate_rounded,
      title: l10n.language,
      child: Row(
        children: languages.map((lang) {
          final isSelected = lang.code == selectedCode;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  HapticFeedback.selectionClick();
                  ref.read(localeProvider.notifier).state = Locale(lang.code);
                  try {
                    final prefs =
                        await ref.read(sharedPreferencesProvider.future);
                    await SettingsService(prefs).saveLocale(lang.code);
                  } catch (_) {}
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? theme.primaryColor.withValues(alpha: 0.14)
                        : theme.inputFillColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? theme.primaryColor
                          : theme.cardBorderColor,
                      width: isSelected ? 1.6 : 1,
                    ),
                  ),
                  child: Text(
                    lang.label,
                    style: theme.bodyStyle(
                      fontSize: 13.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected
                          ? theme.primaryColor
                          : theme.textSecondaryColor,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildHomeWidgetCard(ThemeConfig theme, AppLocalizations l10n) {
    return _SectionCard(
      theme: theme,
      icon: Icons.widgets_rounded,
      title: l10n.homeWidgetTitle,
      subtitle: l10n.homeWidgetSubtitle,
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: FilledButton.icon(
              onPressed: () async {
                HapticFeedback.lightImpact();
                final pinned =
                    await WidgetSyncService.instance.requestPinWidget();
                if (!mounted || pinned) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  theme.buildSnackBar(
                    message: l10n.widgetPinUnsupported,
                    icon: Icons.widgets_outlined,
                    duration: const Duration(seconds: 4),
                  ),
                );
              },
              icon: const Icon(Icons.add_to_home_screen_rounded, size: 18),
              label: Text(
                l10n.addHomeWidget,
                style: theme.bodyStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: theme.onPrimaryColor,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: theme.primaryColor,
                foregroundColor: theme.onPrimaryColor,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: OutlinedButton.icon(
              onPressed: _isRefreshingWidget
                  ? null
                  : () async {
                      HapticFeedback.selectionClick();
                      setState(() => _isRefreshingWidget = true);
                      final ok =
                          await WidgetSyncService.instance.requestRefresh();
                      if (!mounted) return;
                      setState(() => _isRefreshingWidget = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        theme.buildSnackBar(
                          message: ok
                              ? l10n.widgetRefreshed
                              : l10n.connectionFailed,
                          icon: ok
                              ? Icons.check_circle_rounded
                              : Icons.error_outline_rounded,
                          isSuccess: ok,
                          isError: !ok,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
              icon: _isRefreshingWidget
                  ? SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(theme.primaryColor),
                      ),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                l10n.refreshWidget,
                style: theme.bodyStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.textPrimaryColor,
                side: BorderSide(color: theme.cardBorderColor),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSleepTimerCard(ThemeConfig theme, AppLocalizations l10n) {
    return Consumer(
      builder: (context, ref, _) {
        final timerState = ref.watch(sleepTimerProvider);
        final isActive = timerState.isActive;

        return _SectionCard(
          theme: theme,
          icon: Icons.bedtime_rounded,
          title: l10n.sleepTimer,
          trailing: isActive
              ? Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: theme.primaryColor,
                    shape: BoxShape.circle,
                  ),
                )
              : null,
          child: isActive
              ? _buildActiveTimer(timerState, theme, l10n)
              : _buildTimerOptions(theme, l10n),
        );
      },
    );
  }

  Widget _buildActiveTimer(
    SleepTimerState timerState,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) {
    final remaining = timerState.remaining;
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);
    final timeStr = hours > 0
        ? '${hours}h ${minutes.toString().padLeft(2, '0')}m ${seconds.toString().padLeft(2, '0')}s'
        : '$minutes:${seconds.toString().padLeft(2, '0')}';

    return Column(
      children: [
        Text(
          timeStr,
          style: theme.tabularStyle(
            fontSize: 34,
            fontWeight: FontWeight.w700,
            color: theme.primaryColor,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.sleepTimerActive,
          style: theme.bodyStyle(fontSize: 12.5, color: theme.textSecondaryColor),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => ref.read(sleepTimerProvider.notifier).cancel(),
            icon: const Icon(Icons.close_rounded, size: 18),
            label: Text(l10n.cancelTimer),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.errorColor,
              side: BorderSide(color: theme.errorColor.withValues(alpha: 0.45)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTimerOptions(ThemeConfig theme, AppLocalizations l10n) {
    final isTr = Localizations.localeOf(context).languageCode == 'tr';
    final presets = [
      (label: isTr ? '15 dk' : '15m', minutes: 15),
      (label: isTr ? '30 dk' : '30m', minutes: 30),
      (label: isTr ? '45 dk' : '45m', minutes: 45),
      (label: isTr ? '1 sa' : '1h', minutes: 60),
    ];

    return Column(
      children: [
        Row(
          children: presets.map((preset) {
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(sleepTimerProvider.notifier)
                        .start(Duration(minutes: preset.minutes));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: theme.inputFillColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.cardBorderColor),
                    ),
                    child: Text(
                      preset.label,
                      style: theme.bodyStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _customMinutesController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: theme.bodyStyle(fontSize: 14.5),
                decoration: InputDecoration(
                  hintText: l10n.minutes,
                  hintStyle: theme.bodyStyle(
                    fontSize: 14,
                    color: theme.textSecondaryColor.withValues(alpha: 0.6),
                  ),
                  filled: true,
                  fillColor: theme.inputFillColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: theme.cardBorderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: theme.cardBorderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        BorderSide(color: theme.primaryColor, width: 1.6),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: () {
                FocusScope.of(context).unfocus();
                final minutes =
                    int.tryParse(_customMinutesController.text.trim());
                if (minutes != null && minutes >= 1 && minutes <= 1440) {
                  ref
                      .read(sleepTimerProvider.notifier)
                      .start(Duration(minutes: minutes));
                  _customMinutesController.clear();
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    theme.buildSnackBar(
                      message: '1–1440 ${l10n.minutes.toLowerCase()}',
                      icon: Icons.info_outline_rounded,
                      isError: true,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: theme.primaryColor,
                foregroundColor: theme.onPrimaryColor,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                l10n.start,
                style: theme.bodyStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: theme.onPrimaryColor,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  final ThemeConfig theme;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  const _SectionCard({
    required this.theme,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: theme.cardBorderColor),
        boxShadow: theme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: theme.primaryColor, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.displayStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: theme.bodyStyle(
                fontSize: 12.5,
                color: theme.textSecondaryColor,
              ),
            ),
          ],
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
