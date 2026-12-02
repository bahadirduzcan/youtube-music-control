import 'package:controlapp/l10n/app_localizations.dart';

/// Form validation utilities for connection settings.
class ConnectionValidators {
  ConnectionValidators._();

  /// Validates IPv4 address or hostname.
  static String? validateHost(String? value, [AppLocalizations? l10n]) {
    if (value == null || value.trim().isEmpty) {
      return l10n?.enterValidHost ?? 'Host is required';
    }

    final trimmed = value.trim();

    // IPv4 validation: x.x.x.x where x is 0-255
    final ipv4Regex = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');
    if (ipv4Regex.hasMatch(trimmed)) {
      final parts = trimmed.split('.');
      for (final part in parts) {
        final num = int.tryParse(part);
        if (num == null || num < 0 || num > 255) {
          return l10n?.enterValidHost ?? 'Invalid IP address (0-255 range)';
        }
      }
      return null;
    }

    // Hostname validation (supports mDNS .local hostnames)
    final hostnameRegex =
        RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9\-\.]{0,61}[a-zA-Z0-9])?$');
    if (hostnameRegex.hasMatch(trimmed)) {
      return null;
    }

    return l10n?.enterValidHost ?? 'Enter a valid IP address or hostname';
  }

  /// Validates port number (1-65535).
  static String? validatePort(String? value, [AppLocalizations? l10n]) {
    if (value == null || value.trim().isEmpty) {
      return l10n?.enterValidPort ?? 'Port is required';
    }

    final port = int.tryParse(value.trim());
    if (port == null) {
      return l10n?.invalidPort ?? 'Port must be a number';
    }

    if (port < 1 || port > 65535) {
      return l10n?.enterValidPort ?? 'Port must be between 1-65535';
    }

    return null;
  }

  /// Validates auth ID (non-empty, minimum 3 characters).
  static String? validateAuthId(String? value, [AppLocalizations? l10n]) {
    if (value == null || value.trim().isEmpty) {
      return l10n?.enterAuthId ?? 'Auth ID is required';
    }

    if (value.trim().length < 3) {
      return l10n?.enterAuthId ?? 'Auth ID must be at least 3 characters';
    }

    return null;
  }
}
