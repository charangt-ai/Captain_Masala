// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:flutter/material.dart';

Future<void> shareOrDownloadBytes(
  BuildContext? context, {
  required Uint8List bytes,
  required String filename,
  required String mimeType,
  String? subject,
}) async {
  final blob = html.Blob([bytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', filename)
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
}

Future<void> shareOrDownloadText(
  BuildContext? context, {
  required String content,
  required String filename,
  required String mimeType,
  String? subject,
}) async {
  final bytes = Uint8List.fromList(utf8.encode(content));
  await shareOrDownloadBytes(
    context,
    bytes: bytes,
    filename: filename,
    mimeType: mimeType,
    subject: subject,
  );
}
