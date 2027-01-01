import 'dart:convert';

import 'package:flutter/material.dart';

import 'device_credentials.dart';
import 'transport_routes.dart';
import 'ws_client.dart';

/// Only known v1 grants appear as confirmed. Never render a server error body.
class DeviceAccess {
  final String version;
  final bool files;
  const DeviceAccess(this.version, this.files);

  static DeviceAccess? parse(Object? data, String agentId) {
    if (data is! Map ||
        data['schema'] != 'phone-agent/access/v1' ||
        data['role'] != agentId) {
      return null;
    }
    final version = data['core_version'];
    final caps = data['capabilities'];
    if (version is! String ||
        !RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$').hasMatch(version) ||
        caps is! Map ||
        caps['submit'] != true ||
        caps['replay'] != true ||
        caps['upload'] is! bool ||
        caps['download'] != caps['upload']) {
      return null;
    }
    return DeviceAccess(version, caps['upload'] as bool);
  }
}

class AccessCard extends StatefulWidget {
  const AccessCard({
    super.key,
    required this.agentId,
    required this.host,
    required this.port,
    required this.version,
    required this.revision,
  });
  final String agentId;
  final String host;
  final int port;
  final String? version;
  final int revision;

  @override
  State<AccessCard> createState() => _AccessCardState();
}

class _AccessCardState extends State<AccessCard> {
  late Future<String> _status;
  TransportPath? get _route =>
      WsClientRegistry.activeRoutes.value[widget.agentId];
  TransportPath? _confirmed;

  @override
  void initState() {
    super.initState();
    _confirmed = _route;
    _status = _load();
    WsClientRegistry.activeRoutes.addListener(_onRoute);
  }

  @override
  void dispose() {
    WsClientRegistry.activeRoutes.removeListener(_onRoute);
    super.dispose();
  }

  void _onRoute() {
    if (_route == _confirmed) return;
    setState(() {
      _confirmed = _route;
      _status = _load();
    });
  }

  @override
  void didUpdateWidget(AccessCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision ||
        widget.agentId != oldWidget.agentId ||
        widget.host != oldWidget.host ||
        widget.port != oldWidget.port) {
      _confirmed = _route;
      _status = _load();
    }
  }

  Future<String> _load() async {
    final host = widget.host;
    final port = widget.port;
    final id = widget.agentId;
    try {
      final token = await DeviceCredentials.load(host, port);
      if (token == null || token.isEmpty) return '等待配对';
      final response = await TransportRoutes.instance.get(
        host,
        port,
        '/v1/access',
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 401) return '凭据无效，请重新配对';
      if (response.statusCode == 404) return '服务端未提供权限查询';
      if (response.statusCode != 200) return '暂时无法确认权限';
      final access = DeviceAccess.parse(jsonDecode(response.body), id);
      if (access == null) return '未识别的权限信息';
      final scope = access.files ? '文本与文件' : '仅文本';
      return '已配对 · $scope · Core ${access.version}';
    } catch (_) {
      return '暂时无法确认权限';
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = switch (_confirmed) {
      TransportPath.direct => '直连',
      TransportPath.vps => '主线路',
      TransportPath.standby => '备用线路',
      null => '会话未连接',
    };
    final version = widget.version;
    return Card(
      child: FutureBuilder<String>(
        future: _status,
        builder: (context, snapshot) {
          final busy = snapshot.connectionState != ConnectionState.done;
          return ListTile(
            leading: const Icon(Icons.phonelink_lock_outlined),
            isThreeLine: true,
            title: const Text('设备与连接'),
            subtitle: Text(
              [
                [route, if (version != null) 'App $version'].join(' · '),
                busy ? '正在查询权限…' : (snapshot.data ?? '未确认'),
              ].join('\n'),
            ),
            trailing: IconButton(
              tooltip: '刷新设备权限',
              icon: const Icon(Icons.refresh),
              onPressed: busy ? null : () => setState(() => _status = _load()),
            ),
          );
        },
      ),
    );
  }
}
