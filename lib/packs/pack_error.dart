/// Why a pack was refused. Packs are data-only, so every failure is a
/// validation failure; the message is shown as-is in the Customization list.
library;

enum PackFailure {
  badManifest,
  unknownKey,
  missingKey,
  badValue,
  tooLarge,
  tooManyFiles,
  badFileType,
  unsafePath,
  badArchive,
  hashMismatch,
  unsupported,
  unsafeSvg,
  lowContrast,
}

class PackException implements Exception {
  PackException(this.reason, this.message);

  final PackFailure reason;
  final String message;

  @override
  String toString() => message;
}
