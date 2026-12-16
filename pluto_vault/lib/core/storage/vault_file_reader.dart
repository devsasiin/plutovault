import 'dart:convert';
import 'dart:io';

import '../security/vault_format.dart';

class VaultFileTooLarge implements Exception {
  const VaultFileTooLarge();
}

/// Bounded read-only access shared by vault inspection and authenticated opens.
Future<String?> readVaultFile(File file) async {
  final type = await FileSystemEntity.type(file.path, followLinks: false);
  if (type != FileSystemEntityType.notFound &&
      type != FileSystemEntityType.file) {
    throw const FileSystemException('Expected a regular vault file.');
  }
  final RandomAccessFile handle;
  try {
    handle = await file.open();
  } on PathNotFoundException {
    return null;
  }
  try {
    final length = await handle.length();
    if (length > VaultFormat.maxFileBytes) throw const VaultFileTooLarge();
    final bytes = await handle.read(length + 1);
    if (bytes.length != length) {
      throw const FileSystemException('Vault changed while reading.');
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const FormatException('Vault file is not valid UTF-8.');
    }
  } finally {
    await handle.close();
  }
}
