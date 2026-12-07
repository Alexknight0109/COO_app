// Live check of SubmeterAwsLink.
// Usage: dart run tool/submeter_aws_check.dart <cert-dir> [topic]
// Exit codes: 0 messages received, 2 connected but none received,
// 3 never connected, 64 bad usage.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:ahu_dashboard/services/submeter_aws_link.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    print('usage: dart run tool/submeter_aws_check.dart <cert-dir>');
    exit(64);
  }
  var count = 0;
  var everConnected = false;
  final link = SubmeterAwsLink(
    certDir: args.first,
    topic: args.length > 1 ? args[1] : SubmeterAwsLink.defaultTopic,
    onMessage: (topic, payload) {
      count++;
      final head = payload.length > 120 ? payload.substring(0, 120) : payload;
      print('[$count] $topic  $head');
    },
  );
  unawaited(link.start());
  final until = DateTime.now().add(const Duration(seconds: 25));
  while (DateTime.now().isBefore(until)) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (link.connected) everConnected = true;
  }
  link.stop();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  print('messages: $count, connected: $everConnected');
  exit(count > 0 ? 0 : (everConnected ? 2 : 3));
}
