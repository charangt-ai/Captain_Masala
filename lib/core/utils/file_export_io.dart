import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<void> shareOrDownloadBytes(
  BuildContext? context, {
  required Uint8List bytes,
  required String filename,
  required String mimeType,
  String? subject,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);

  Rect? shareOrigin;
  if (context != null && context.mounted) {
    final box = context.findRenderObject() as RenderBox?;
    if (box != null) {
      shareOrigin = box.localToGlobal(Offset.zero) & box.size;
    }
  }

  await Share.shareXFiles(
    [XFile(file.path, mimeType: mimeType, name: filename)],
    subject: subject,
    sharePositionOrigin: shareOrigin,
  );
}

Future<void> shareOrDownloadText(
  BuildContext? context, {
  required String content,
  required String filename,
  required String mimeType,
  String? subject,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsString(content, flush: true);

  Rect? shareOrigin;
  if (context != null && context.mounted) {
    final box = context.findRenderObject() as RenderBox?;
    if (box != null) {
      shareOrigin = box.localToGlobal(Offset.zero) & box.size;
    }
  }

  await Share.shareXFiles(
    [XFile(file.path, mimeType: mimeType, name: filename)],
    subject: subject,
    sharePositionOrigin: shareOrigin,
  );
}
