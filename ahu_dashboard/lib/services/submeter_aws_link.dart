// Uses print (not debugPrint) so this file also runs under plain `dart run`.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

/// Direct, read-only link to AWS IoT for the sub-meter's topic.
///
/// Connects over MQTT 3.1.1 with mutual TLS (port 8883). It only subscribes;
/// it never publishes. AWS allows one connection per client id, so create one
/// instance and call [start] once.
class SubmeterAwsLink {
  SubmeterAwsLink({
    required this.certDir,
    required this.onMessage,
    this.host = 'al924mkqhctlg-ats.iot.ap-south-1.amazonaws.com',
    this.port = 8883,
    this.clientId = 'em4m-7821846CB408',
    this.topic = defaultTopic,
  });

  /// The meter's own topic. The AWS IoT policy allows subscribe only on this
  /// exact topic; a wildcard such as `selec/wifi-converter/#` is refused and
  /// AWS then drops the connection.
  static const String defaultTopic = 'selec/wifi-converter/78:21:84:6C:B4:08';

  static const String rootCaFile = 'AmazonRootCA1.pem';
  static const String certFile = 'certificate.pem.crt';
  static const String keyFile = 'private.pem.key';

  final String certDir;
  final void Function(String topic, String payload) onMessage;
  final String host;
  final int port;
  final String clientId;
  final String topic;

  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _updatesSub;
  Timer? _retryTimer;
  bool _started = false;
  bool _stopped = false;
  bool _connecting = false;
  int _retrySeconds = 5;

  /// True when the three certificate files exist in [certDir].
  static bool certsPresent(String certDir) {
    try {
      return [rootCaFile, certFile, keyFile]
          .every((f) => File(_join(certDir, f)).existsSync());
    } catch (_) {
      return false;
    }
  }

  bool get connected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  /// Connects and keeps the link up: on failure or disconnect it retries with a
  /// growing delay (5 s up to 60 s). Does nothing (and never throws) when the
  /// certificate files are missing. Safe to call once.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _stopped = false;
    if (!certsPresent(certDir)) {
      print('SubmeterAwsLink: certificate files missing in $certDir; not starting');
      return;
    }
    await _connect();
  }

  void stop() {
    _stopped = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    _teardown();
    print('SubmeterAwsLink: stopped');
  }

  Future<void> _connect() async {
    if (_stopped || _connecting) return;
    _connecting = true;
    try {
      _teardown();
      final ctx = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(_join(certDir, rootCaFile))
        ..useCertificateChain(_join(certDir, certFile))
        ..usePrivateKey(_join(certDir, keyFile));

      final client = MqttServerClient.withPort(host, clientId, port)
        ..secure = true
        ..securityContext = ctx
        ..keepAlivePeriod = 30
        ..connectTimeoutPeriod = 10000
        ..autoReconnect = false
        ..logging(on: false)
        ..setProtocolV311();
      client.connectionMessage =
          MqttConnectMessage().withClientIdentifier(clientId).startClean();
      client.onDisconnected = _onDisconnected;
      _client = client;

      print('SubmeterAwsLink: connecting to $host:$port as $clientId');
      await client.connect();
      if (!connected) {
        throw StateError('state ${client.connectionStatus?.state}');
      }
      print('SubmeterAwsLink: connected; subscribing to $topic');
      _retrySeconds = 5;
      _updatesSub = client.updates?.listen(_onUpdates);
      client.subscribe(topic, MqttQos.atMostOnce);
    } catch (e) {
      print('SubmeterAwsLink: connect failed (${e.runtimeType})');
      _teardown();
      _scheduleRetry();
    } finally {
      _connecting = false;
    }
  }

  void _onUpdates(List<MqttReceivedMessage<MqttMessage>> messages) {
    for (final m in messages) {
      final msg = m.payload;
      if (msg is! MqttPublishMessage) continue;
      String payload;
      try {
        payload = utf8.decode(msg.payload.message, allowMalformed: true);
      } catch (_) {
        payload = '';
      }
      try {
        onMessage(m.topic, payload);
      } catch (e) {
        print('SubmeterAwsLink: onMessage handler error (${e.runtimeType})');
      }
    }
  }

  void _onDisconnected() {
    if (_stopped) return;
    print('SubmeterAwsLink: disconnected');
    if (_connecting) return; // a failed connect schedules its own retry
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_stopped || _retryTimer != null) return;
    final delay = _retrySeconds;
    _retrySeconds = (_retrySeconds * 2).clamp(5, 60);
    print('SubmeterAwsLink: retrying in $delay s');
    _retryTimer = Timer(Duration(seconds: delay), () {
      _retryTimer = null;
      _connect();
    });
  }

  void _teardown() {
    _updatesSub?.cancel();
    _updatesSub = null;
    final c = _client;
    _client = null;
    if (c != null) {
      c.onDisconnected = null;
      try {
        c.disconnect();
      } catch (_) {}
    }
  }

  static String _join(String dir, String name) =>
      dir.endsWith(Platform.pathSeparator) || dir.endsWith('/')
          ? '$dir$name'
          : '$dir${Platform.pathSeparator}$name';
}
