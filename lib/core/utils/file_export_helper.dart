import 'dart:typed_data';
import 'package:flutter/material.dart';

import 'file_export_io.dart' if (dart.library.html) 'file_export_web.dart' as impl;

class FileExportHelper {
  static Future<void> shareOrDownloadBytes(
    BuildContext? context, {
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    String? subject,
  }) {
    return impl.shareOrDownloadBytes(
      context,
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
      subject: subject,
    );
  }

  static Future<void> shareOrDownloadText(
    BuildContext? context, {
    required String content,
    required String filename,
    required String mimeType,
    String? subject,
  }) {
    return impl.shareOrDownloadText(
      context,
      content: content,
      filename: filename,
      mimeType: mimeType,
      subject: subject,
    );
  }
}
