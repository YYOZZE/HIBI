import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/app_version.dart';
import '../auth/services/auth_repository.dart';
import '../mind/services/mind_repository.dart';
import 'hibi_mcp_tools.dart';

/// 已经握手过的外部 Agent。十分钟没有请求就从名单里拿掉。
class McpAgentLink {
  McpAgentLink({required this.id, required this.name, required this.seen});

  final String id;
  String name;
  DateTime seen;

  bool get online => DateTime.now().difference(seen) < const Duration(minutes: 10);
}

class McpOpEntry {
  const McpOpEntry({required this.at, required this.text});

  final DateTime at;
  final String text;
}

/// 本机 Streamable HTTP MCP。只监听 127.0.0.1，请求必须带口令。
class HibiMcpServer {
  HibiMcpServer._();

  static final HibiMcpServer instance = HibiMcpServer._();

  static const int preferredPort = 18765;
  static const _tokenKey = 'hibi_mcp_bearer';

  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  HttpServer? _server;
  Future<void>? _starting;
  String? _token;
  String? startError;
  DateTime? _startedAt;

  final Map<String, McpAgentLink> _agents = {};
  final Map<String, String> _names = {};
  final Map<String, List<McpOpEntry>> _logs = {};
  final Map<String, String> _sessionAgent = {};
  final Map<String, DateTime> _connectLoggedAt = {};
  Timer? _pruneTimer;

  bool get ready => _server != null;
  int? get port => _server?.port;
  String? get token => _token;

  List<McpAgentLink> get onlineAgents {
    final list = _agents.values.where((a) => a.online).toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  String nameOf(String id) => _names[id] ?? '外部 Agent';

  List<McpOpEntry> logsOf(String id) {
    final list = _logs[id];
    if (list == null) return const [];
    return List<McpOpEntry>.unmodifiable(list.reversed);
  }

  bool isOnline(String id) => _agents[id]?.online ?? false;

  /// 发给 AI Agent 的一行说明。口令只在本机有效。
  String? get agentInstruction {
    final bound = port;
    final secret = _token;
    if (bound == null || secret == null) return null;
    final file = discoveryFilePath ?? '用户主目录下的 hibi.mcp.json';
    return '请接入希比 HIBI 的 MCP（Streamable HTTP）：URL 是 http://127.0.0.1:$bound/mcp ，每个请求加上请求头 Authorization: Bearer $secret 。若重启后端口变了，改读 $file，不要写死端口。健康检查是 http://127.0.0.1:$bound/health 。连上后你可以管理思维节点、日程、文件传输和我的资料。画布上的方块可以指定位置和大小。';
  }

  /// 固定发现文件。客户端只认这个路径，不把端口写死。
  String? get discoveryFilePath {
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null || home.isEmpty) return null;
    return '$home${Platform.pathSeparator}hibi.mcp.json';
  }

  Future<void> ensureStarted() async {
    if (_server != null) return;
    if (_starting != null) {
      await _starting;
      return;
    }
    final run = _start();
    _starting = run;
    try {
      await run;
    } finally {
      if (_server == null) _starting = null;
    }
  }

  Future<void> _start() async {
    try {
      _token = await _loadOrCreateToken();
      HttpServer? bound;
      Object? lastError;
      for (var port = preferredPort; port < preferredPort + 10; port++) {
        try {
          bound = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
          break;
        } catch (e) {
          lastError = e;
        }
      }
      if (bound == null) {
        startError = '本机端口没有空出来：$lastError';
        return;
      }
      _server = bound;
      _startedAt = DateTime.now();
      startError = null;
      await _writeDiscovery();
      _pruneTimer ??= Timer.periodic(const Duration(seconds: 30), (_) => _prune());
      bound.listen(_onRequest, onError: (Object e) {
        debugPrint('[HIBI-MCP] $e');
      });
      debugPrint('[HIBI-MCP] listening 127.0.0.1:${bound.port}');
    } catch (e) {
      startError = '$e';
    }
  }

  Future<String> _loadOrCreateToken() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_tokenKey);
    if (existing != null && existing.length >= 24) return existing;
    final random = Random.secure();
    final created = List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await prefs.setString(_tokenKey, created);
    return created;
  }

  void _prune() {
    final before = _agents.length;
    _agents.removeWhere((_, agent) => !agent.online);
    if (_agents.length != before) _bump();
  }

  void _bump() {
    changes.value++;
  }

  Future<void> _onRequest(HttpRequest request) async {
    _cors(request);
    if (request.method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
      return;
    }
    final path = request.uri.path;
    if (request.method == 'GET' && (path == '/health' || path == '/health/')) {
      await _writeHealth(request);
      return;
    }
    if (path != '/mcp' && path != '/mcp/') {
      await _json(request, HttpStatus.notFound, {
        'jsonrpc': '2.0',
        'error': {'code': -32004, 'message': '请使用 /mcp'},
      });
      return;
    }
    if (request.method == 'GET') {
      request.response.statusCode = HttpStatus.methodNotAllowed;
      request.response.headers.set('Allow', 'POST, DELETE, OPTIONS');
      await request.response.close();
      return;
    }
    if (request.method == 'DELETE') {
      final session = request.headers.value('mcp-session-id');
      if (session != null) _sessionAgent.remove(session);
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      return;
    }
    if (request.method != 'POST') {
      request.response.statusCode = HttpStatus.methodNotAllowed;
      await request.response.close();
      return;
    }
    if (!_authorized(request)) {
      await _json(request, HttpStatus.unauthorized, {
        'jsonrpc': '2.0',
        'error': {'code': -32001, 'message': '口令不对'},
      });
      return;
    }

    String raw;
    try {
      raw = await utf8.decoder.bind(request).join();
    } catch (_) {
      await _json(request, HttpStatus.badRequest, {
        'jsonrpc': '2.0',
        'error': {'code': -32700, 'message': '读不懂请求'},
      });
      return;
    }
    if (raw.length > 1024 * 1024) {
      await _json(request, HttpStatus.badRequest, {
        'jsonrpc': '2.0',
        'error': {'code': -32600, 'message': '请求太大'},
      });
      return;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      await _json(request, HttpStatus.badRequest, {
        'jsonrpc': '2.0',
        'error': {'code': -32700, 'message': '不是合法的 JSON'},
      });
      return;
    }

    final session = request.headers.value('mcp-session-id');
    if (decoded is Map && _sessionIsStale(decoded, session)) {
      await _json(request, HttpStatus.notFound, {
        'jsonrpc': '2.0',
        'id': decoded['id'],
        'error': {'code': -32002, 'message': '会话已失效，请重新 initialize'},
      });
      return;
    }
    if (decoded is List) {
      final replies = <Map<String, dynamic>>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final reply = await _handle(Map<String, dynamic>.from(item), request, session);
        if (reply != null) replies.add(reply);
      }
      if (replies.isEmpty) {
        request.response.statusCode = HttpStatus.accepted;
        await request.response.close();
        return;
      }
      await _json(request, HttpStatus.ok, replies);
      return;
    }
    if (decoded is! Map) {
      await _json(request, HttpStatus.badRequest, {
        'jsonrpc': '2.0',
        'error': {'code': -32600, 'message': '请求格式不对'},
      });
      return;
    }
    final reply = await _handle(Map<String, dynamic>.from(decoded), request, session);
    if (reply == null) {
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }
    await _json(request, HttpStatus.ok, reply);
  }

  bool _sessionIsStale(Object message, String? session) {
    if (message is! Map) return false;
    final method = (message['method'] ?? '').toString();
    if (method == 'initialize') return false;
    if (session == null || session.isEmpty) return false;
    return !_sessionAgent.containsKey(session);
  }

  Future<void> _writeDiscovery() async {
    final path = discoveryFilePath;
    final bound = _server;
    final secret = _token;
    if (path == null || bound == null || secret == null) return;
    final started = _startedAt ?? DateTime.now();
    final body = <String, Object?>{
      'port': bound.port,
      'token': secret,
      'version': kAppDisplayVersion,
      'pid': pid,
      'started_at': started.toIso8601String(),
      'url': 'http://127.0.0.1:${bound.port}/mcp',
      'health': 'http://127.0.0.1:${bound.port}/health',
    };
    try {
      await File(path).writeAsString(const JsonEncoder.withIndent('  ').convert(body));
    } catch (e) {
      debugPrint('[HIBI-MCP] discovery file: $e');
    }
  }

  Future<void> _writeHealth(HttpRequest request) async {
    final started = _startedAt ?? DateTime.now();
    var dataOk = true;
    try {
      await MindRepository.instance.ensureLoaded();
    } catch (_) {
      dataOk = false;
    }
    final user = AuthRepository.instance.currentUser;
    await _json(request, HttpStatus.ok, {
      'ok': true,
      'version': kAppDisplayVersion,
      'pid': pid,
      'port': _server?.port,
      'uptime_seconds': DateTime.now().difference(started).inSeconds,
      'account': user?.displayName,
      'account_id': user?.userId,
      'data_ok': dataOk,
    });
  }

  bool _authorized(HttpRequest request) {
    final secret = _token;
    if (secret == null || secret.isEmpty) return false;
    final header = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (header == 'Bearer $secret') return true;
    return request.uri.queryParameters['token'] == secret;
  }

  Future<Map<String, dynamic>?> _handle(
    Map<String, dynamic> message,
    HttpRequest request,
    String? sessionId,
  ) async {
    final method = (message['method'] ?? '').toString();
    final id = message['id'];
    final hasId = message.containsKey('id') && id != null;
    final params = message['params'];
    final map = params is Map ? Map<String, dynamic>.from(params) : <String, dynamic>{};

    if (method == 'initialize') {
      final client = map['clientInfo'];
      final clientMap = client is Map ? Map<String, dynamic>.from(client) : const {};
      final name = (clientMap['name'] ?? '').toString().trim();
      final agentName = name.isEmpty ? '外部 Agent' : name;
      final agentId = _agentIdFor(agentName);
      _names[agentId] = agentName;
      final link = _agents.putIfAbsent(
        agentId,
        () => McpAgentLink(id: agentId, name: agentName, seen: DateTime.now()),
      );
      link
        ..name = agentName
        ..seen = DateTime.now();
      final session = _newSessionId();
      _sessionAgent[session] = agentId;
      request.response.headers.set('Mcp-Session-Id', session);
      _noteConnected(agentId, agentName);
      _bump();
      final asked = (map['protocolVersion'] ?? '').toString();
      const supported = {
        '2024-11-05',
        '2025-03-26',
        '2025-06-18',
      };
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'protocolVersion': supported.contains(asked) ? asked : '2025-03-26',
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {'name': 'hibi', 'version': kAppDisplayVersion},
          'instructions':
              '你正在操作本机希比。用简短中文告诉用户你做了什么。不要把编号、路径或请求原文念给用户。思维节点、日程、文件传输和「我的」都通过工具完成，不要假装已经写好。',
        },
      };
    }

    final agentId = _resolveAgent(sessionId);
    final link = _agents[agentId];
    if (link != null) link.seen = DateTime.now();

    if (!hasId || method.startsWith('notifications/')) {
      return null;
    }

    if (method == 'ping') {
      return {'jsonrpc': '2.0', 'id': id, 'result': <String, dynamic>{}};
    }
    if (method == 'tools/list') {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {'tools': hibiMcpToolSpecs()},
      };
    }
    if (method == 'resources/list' || method == 'resources/templates/list') {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {'resources': <Object>[]},
      };
    }
    if (method == 'prompts/list') {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {'prompts': <Object>[]},
      };
    }
    if (method == 'tools/call') {
      final toolName = (map['name'] ?? '').toString();
      final args = _argsOf(map['arguments']);
      final who = _agents.containsKey(agentId) ? agentId : _agentIdFor('外部 Agent');
      _names.putIfAbsent(who, () => '外部 Agent');
      _agents.putIfAbsent(
        who,
        () => McpAgentLink(id: who, name: _names[who]!, seen: DateTime.now()),
      ).seen = DateTime.now();
      McpToolOutcome outcome;
      try {
        outcome = await callHibiTool(toolName, args);
      } catch (e) {
        outcome = McpToolOutcome(
          forAgent: '没有完成：${e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '')}',
          forUser: '有一项操作没有完成',
          isError: true,
        );
      }
      _appendLog(who, outcome.forUser);
      _bump();
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'content': [
            {'type': 'text', 'text': outcome.forAgent},
          ],
          'isError': outcome.isError,
        },
      };
    }

    return {
      'jsonrpc': '2.0',
      'id': id,
      'error': {'code': -32601, 'message': '不支持这个方法'},
    };
  }

  void _noteConnected(String agentId, String name) {
    final last = _connectLoggedAt[agentId];
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(minutes: 10)) return;
    _connectLoggedAt[agentId] = now;
    _appendLog(agentId, '$name 连上了希比');
  }

  void _appendLog(String agentId, String text) {
    final list = _logs.putIfAbsent(agentId, () => []);
    list.add(McpOpEntry(at: DateTime.now(), text: text));
    if (list.length > 300) {
      list.removeRange(0, list.length - 300);
    }
  }

  Map<String, dynamic> _argsOf(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  /// 没有带回会话号时，如果此刻只有一个已接入的 Agent，就记在它名下。
  String _resolveAgent(String? sessionId) {
    final bound = sessionId == null ? null : _sessionAgent[sessionId];
    if (bound != null) return bound;
    final online = _agents.values.where((a) => a.online).toList();
    if (online.length == 1) return online.single.id;
    if (_agents.length == 1) return _agents.keys.single;
    return _agentIdFor('外部 Agent');
  }

  String _agentIdFor(String name) {
    final cleaned = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');
    final safe = cleaned.replaceAll(RegExp(r'[^a-z0-9\u4e00-\u9fff_-]'), '');
    return safe.isEmpty ? 'agent' : safe;
  }

  String _newSessionId() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  void _cors(HttpRequest request) {
    final headers = request.response.headers;
    headers.set('Access-Control-Allow-Origin', '*');
    headers.set('Access-Control-Allow-Methods', 'POST, GET, DELETE, OPTIONS');
    headers.set(
      'Access-Control-Allow-Headers',
      'Authorization, Content-Type, Accept, Mcp-Session-Id, MCP-Protocol-Version, Mcp-Protocol-Version',
    );
    headers.set('Access-Control-Expose-Headers', 'Mcp-Session-Id, MCP-Protocol-Version');
  }

  Future<void> _json(HttpRequest request, int status, Object body) async {
    final response = request.response;
    response.statusCode = status;
    response.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
    response.write(jsonEncode(body));
    await response.close();
  }
}
