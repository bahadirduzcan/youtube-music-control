import 'package:controlapp/l10n/app_localizations.dart';

/// Form validation utilities for connection settings.
class ConnectionValidators {
  ConnectionValidators._();

  static final RegExp _ipv4Regex =
      RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');
  static final RegExp _numericDotsOnlyRegex = RegExp(r'^[\d\.]+$');
  static final RegExp _hostnameRegex = RegExp(
    r'^[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?)*$',
  );

  /// Validates IPv4 address or hostname.
  static String? validateHost(String? value, [AppLocalizations? l10n]) {
    if (value == null || value.trim().isEmpty) {
      return l10n?.enterValidHost ?? 'Host is required';
    }

    final trimmed = value.trim();
    if (trimmed.length > 253) {
      return l10n?.enterValidHost ?? 'Enter a valid IP address or hostname';
    }

    // IPv4 validation: x.x.x.x where x is 0-255
    if (_ipv4Regex.hasMatch(trimmed)) {
      final parts = trimmed.split('.');
      for (final part in parts) {
        final num = int.tryParse(part);
        if (num == null || num < 0 || num > 255) {
          return l10n?.enterValidHost ?? 'Invalid IP address (0-255 range)';
        }
      }
      return null;
    }

    // Reject malformed all-numeric dot-separated inputs (e.g. 1.2.3.4.5 or 192.168)
    if (_numericDotsOnlyRegex.hasMatch(trimmed)) {
      return l10n?.enterValidHost ?? 'Enter a valid IP address or hostname';
    }

    // RFC-1123 hostname validation (supports mDNS .local hostnames)
    if (_hostnameRegex.hasMatch(trimmed)) {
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
