import 'dart:io';
import 'dart:math';

import '../../app/app_version.dart';
import '../auth/services/auth_repository.dart';
import '../mind/models/mind_node.dart';
import '../mind/services/mind_repository.dart';
import '../schedule/models/schedule_event.dart';
import '../schedule/schedule_event_store.dart';
import '../schedule/schedule_reminder_service.dart';
import '../transfer/service/transfer_client.dart';
import '../transfer/transfer_device_hub.dart';
import '../transfer/transfer_save_path.dart';
import '../transfer/models/transfer_device.dart';

/// 一次工具调用的两份说法：给 Agent 的结果里可以带编号，给界面的句子不带。
class McpToolOutcome {
  const McpToolOutcome({
    required this.forAgent,
    required this.forUser,
    this.isError = false,
  });

  final String forAgent;
  final String forUser;
  final bool isError;
}

List<Map<String, dynamic>> hibiMcpToolSpecs() => [
      _tool(
        'list_mind_nodes',
        '列出希比里全部思维节点的名字、编号和要义。重名时后续操作请用编号。',
        {'type': 'object', 'properties': <String, dynamic>{}},
      ),
      _tool(
        'read_mind_node',
        '读取一个思维节点的要义和画布上每个方块的文字。返回里带节点编号和方块编号，方便之后修改或连线。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string', 'description': '节点编号。重名时必须用它'},
            'title': {'type': 'string', 'description': '思维节点的名字'},
          },
        },
      ),
      _tool(
        'create_mind_node',
        '新建一个思维节点。',
        {
          'type': 'object',
          'properties': {
            'title': {'type': 'string'},
            'essence': {'type': 'string', 'description': '要义，可空'},
          },
          'required': ['title'],
        },
      ),
      _tool(
        'update_mind_node',
        '修改思维节点的名字或要义。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string', 'description': '节点编号。重名时必须用它'},
            'title': {'type': 'string', 'description': '现在的名字'},
            'new_title': {'type': 'string'},
            'essence': {'type': 'string'},
          },
        },
      ),
      _tool(
        'add_mind_note',
        '在思维节点的画布上放一个方块，用户打开该节点就能看见。不填坐标时排在现有内容下方，尺寸按文字长度计算。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string', 'description': '节点编号。重名时必须用它'},
            'title': {'type': 'string', 'description': '思维节点的名字'},
            'text': {'type': 'string'},
            'x': {'type': 'number', 'description': '方块左上角横坐标，可不填'},
            'y': {'type': 'number', 'description': '方块左上角纵坐标，可不填'},
            'width': {'type': 'number', 'description': '方块宽度，可不填'},
            'height': {'type': 'number', 'description': '方块高度，可不填'},
          },
          'required': ['text'],
        },
      ),
      _tool(
        'add_mind_notes',
        '一次在画布上放多个方块。items 里每一项可以带 text、x、y、width、height。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string'},
            'title': {'type': 'string'},
            'items': {
              'type': 'array',
              'items': {'type': 'object'},
            },
          },
          'required': ['items'],
        },
      ),
      _tool(
        'update_mind_block',
        '修改画布上已有方块的文字或位置、大小。block_id 来自读取节点时返回的编号。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string'},
            'title': {'type': 'string'},
            'block_id': {'type': 'string'},
            'text': {'type': 'string'},
            'x': {'type': 'number'},
            'y': {'type': 'number'},
            'width': {'type': 'number'},
            'height': {'type': 'number'},
          },
          'required': ['block_id'],
        },
      ),
      _tool(
        'delete_mind_block',
        '删掉画布上的一个方块。只在用户明确要求删除时调用。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string'},
            'title': {'type': 'string'},
            'block_id': {'type': 'string'},
          },
          'required': ['block_id'],
        },
      ),
      _tool(
        'create_mind_edge',
        '在两个方块之间连一条线。from_id 和 to_id 是方块编号。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string'},
            'title': {'type': 'string'},
            'from_id': {'type': 'string'},
            'to_id': {'type': 'string'},
          },
          'required': ['from_id', 'to_id'],
        },
      ),
      _tool(
        'delete_mind_node',
        '删除一个思维节点。只在用户明确要求删除时调用。',
        {
          'type': 'object',
          'properties': {
            'node_id': {'type': 'string'},
            'title': {'type': 'string'},
          },
        },
      ),
      _tool(
        'list_schedule',
        '查看一段日期里的日程。不填日期时查看从今天起 7 天。',
        {
          'type': 'object',
          'properties': {
            'start_date': {'type': 'string', 'description': 'YYYY-MM-DD'},
            'end_date': {'type': 'string', 'description': 'YYYY-MM-DD'},
          },
        },
      ),
      _tool(
        'create_schedule',
        '新建日程。未说明提醒时默认提前 15 分钟。时间用 ISO8601，例如 2026-12-06T15:00:00。',
        {
          'type': 'object',
          'properties': {
            'title': {'type': 'string'},
            'start_time': {'type': 'string'},
            'end_time': {'type': 'string'},
            'is_all_day': {'type': 'boolean'},
            'location': {'type': 'string'},
            'reminder_minutes': {'type': 'integer'},
            'essence': {'type': 'string', 'description': '要义'},
          },
          'required': ['title', 'start_time', 'end_time'],
        },
      ),
      _tool(
        'update_schedule',
        '修改一条已有日程。用 list_schedule 得到的编号，或用唯一的标题。',
        {
          'type': 'object',
          'properties': {
            'event_id': {'type': 'string'},
            'title': {'type': 'string', 'description': '用来查找的现有标题'},
            'new_title': {'type': 'string'},
            'start_time': {'type': 'string'},
            'end_time': {'type': 'string'},
            'is_all_day': {'type': 'boolean'},
            'location': {'type': 'string'},
            'reminder_minutes': {'type': 'integer'},
            'essence': {'type': 'string'},
          },
        },
      ),
      _tool(
        'delete_schedule',
        '删除一条日程。只在用户明确要求删除时调用。',
        {
          'type': 'object',
          'properties': {
            'event_id': {'type': 'string'},
            'title': {'type': 'string'},
          },
        },
      ),
      _tool(
        'list_nearby_devices',
        '查看传输页已经发现的附近希比设备。传输页没打开时发现不到设备。',
        {'type': 'object', 'properties': <String, dynamic>{}},
      ),
      _tool(
        'send_text',
        '把一段文字发给附近的一台希比。device 填设备名字。',
        {
          'type': 'object',
          'properties': {
            'device': {'type': 'string'},
            'text': {'type': 'string'},
          },
          'required': ['device', 'text'],
        },
      ),
      _tool(
        'send_file',
        '把本机一个文件发给附近的一台希比。device 填设备名字，path 填文件完整路径。',
        {
          'type': 'object',
          'properties': {
            'device': {'type': 'string'},
            'path': {'type': 'string'},
          },
          'required': ['device', 'path'],
        },
      ),
      _tool(
        'list_received_files',
        '查看希比接收文件夹里最近收到的文件。',
        {'type': 'object', 'properties': <String, dynamic>{}},
      ),
      _tool(
        'get_receive_folder',
        '查看文件接收文件夹的位置。',
        {'type': 'object', 'properties': <String, dynamic>{}},
      ),
      _tool(
        'set_receive_folder',
        '更改文件接收文件夹。path 必须是本机已有或可以创建的文件夹。',
        {
          'type': 'object',
          'properties': {
            'path': {'type': 'string'},
          },
          'required': ['path'],
        },
      ),
      _tool(
        'get_my_profile',
        '查看「我的」里的当前账号：登录方式和显示名，以及希比版本。不会返回口令。',
        {'type': 'object', 'properties': <String, dynamic>{}},
      ),
      _tool(
        'set_my_name',
        '修改「我的」里的用户名。',
        {
          'type': 'object',
          'properties': {
            'name': {'type': 'string'},
          },
          'required': ['name'],
        },
      ),
    ];

Map<String, dynamic> _tool(
  String name,
  String description,
  Map<String, dynamic> inputSchema,
) =>
    {
      'name': name,
      'description': description,
      'inputSchema': inputSchema,
    };

Future<McpToolOutcome> callHibiTool(String name, Map<String, dynamic> args) async {
  switch (name) {
    case 'list_mind_nodes':
      return _listMind();
    case 'read_mind_node':
      return _readMind(args);
    case 'create_mind_node':
      return _createMind(args);
    case 'update_mind_node':
      return _updateMind(args);
    case 'add_mind_note':
      return _addMindNote(args);
    case 'add_mind_notes':
      return _addMindNotes(args);
    case 'update_mind_block':
      return _updateMindBlock(args);
    case 'delete_mind_block':
      return _deleteMindBlock(args);
    case 'create_mind_edge':
      return _createMindEdge(args);
    case 'delete_mind_node':
      return _deleteMind(args);
    case 'list_schedule':
      return _listSchedule(args);
    case 'create_schedule':
      return _createSchedule(args);
    case 'update_schedule':
      return _updateSchedule(args);
    case 'delete_schedule':
      return _deleteSchedule(args);
    case 'list_nearby_devices':
      return _listDevices();
    case 'send_text':
      return _sendText(args);
    case 'send_file':
      return _sendFile(args);
    case 'list_received_files':
      return _listReceived();
    case 'get_receive_folder':
      return _getFolder();
    case 'set_receive_folder':
      return _setFolder(args);
    case 'get_my_profile':
      return _profile();
    case 'set_my_name':
      return _setName(args);
    default:
      return McpToolOutcome(
        forAgent: '没有这项功能：$name',
        forUser: '请求了一项希比没有提供的功能',
        isError: true,
      );
  }
}

Future<McpToolOutcome> _listMind() async {
  final repo = MindRepository.instance;
  await repo.ensureLoaded();
  final nodes = repo.nodes;
  if (nodes.isEmpty) {
    const text = '现在还没有思维节点。';
    return const McpToolOutcome(forAgent: text, forUser: '查看了思维节点，目前一个都没有');
  }
  final lines = nodes.map((n) {
    final essence = n.essence.trim();
    final head = '「${n.title}」（编号 ${n.id}）';
    if (essence.isEmpty) return head;
    return '$head：${_clip(essence, 80)}';
  }).join('\n');
  return McpToolOutcome(
    forAgent: '共 ${nodes.length} 个思维节点：\n$lines',
    forUser: '查看了全部思维节点，一共 ${nodes.length} 个',
  );
}

Future<McpToolOutcome> _readMind(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final notes = <String>[];
  for (final raw in node.canvasItems) {
    final type = (raw['type'] ?? '').toString();
    final text = (raw['text'] ?? raw['content'] ?? raw['title'] ?? '').toString().trim();
    if (text.isEmpty) continue;
    if (type == 'line') continue;
    final id = (raw['id'] ?? '').toString();
    notes.add('[$id] ${_clip(text, 500)}');
    if (notes.length >= 40) break;
  }
  final essence = node.essence.trim();
  final buf = StringBuffer('思维节点「${node.title}」（编号 ${node.id}）');
  buf.writeln(essence.isEmpty ? '。还没有写要义。' : '。要义：${_clip(essence, 800)}');
  if (notes.isEmpty) {
    buf.write('白板上还没有文字。');
  } else {
    buf.write('白板上的文字：');
    for (var i = 0; i < notes.length; i++) {
      buf.write('\n${i + 1}. ${notes[i]}');
    }
  }
  return McpToolOutcome(
    forAgent: buf.toString(),
    forUser: '查看了思维节点「${node.title}」',
  );
}

Future<McpToolOutcome> _createMind(Map<String, dynamic> args) async {
  final title = _str(args, 'title');
  if (title.isEmpty) {
    return const McpToolOutcome(
      forAgent: '需要思维节点的名字。',
      forUser: '想新建思维节点，但没有给出名字',
      isError: true,
    );
  }
  final essence = _str(args, 'essence');
  final node = await MindRepository.instance.add(title, essence);
  final extra = essence.isEmpty ? '' : '，要义是「${_clip(essence, 40)}」';
  return McpToolOutcome(
    forAgent: '已经新建思维节点「${node.title}」$extra。编号 ${node.id}。',
    forUser: '新建了思维节点「${node.title}」$extra',
  );
}

Future<McpToolOutcome> _updateMind(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final oldTitle = node.title;
  final newTitle = _str(args, 'new_title');
  final hasEssence = args.containsKey('essence');
  if (newTitle.isEmpty && !hasEssence) {
    return const McpToolOutcome(
      forAgent: '请给出新的名字或新的要义。',
      forUser: '想修改思维节点，但没有说明改什么',
      isError: true,
    );
  }
  final parts = <String>[];
  if (newTitle.isNotEmpty && newTitle != node.title) {
    node.title = newTitle;
    parts.add('名字改为「$newTitle」');
  }
  if (hasEssence) {
    node.essence = _str(args, 'essence');
    parts.add(node.essence.isEmpty ? '清空了要义' : '要义改为「${_clip(node.essence, 40)}」');
  }
  await MindRepository.instance.update(node);
  final detail = parts.join('，');
  return McpToolOutcome(
    forAgent: '已修改思维节点「$oldTitle」：$detail。',
    forUser: '修改了思维节点「$oldTitle」，$detail',
  );
}

Future<McpToolOutcome> _addMindNote(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final text = _str(args, 'text');
  if (text.isEmpty) {
    return const McpToolOutcome(
      forAgent: '要写上白板的文字是空的。',
      forUser: '想在思维节点里写字，但内容是空的',
      isError: true,
    );
  }
  final block = _appendBlock(node, args, text);
  await MindRepository.instance.update(node);
  final clip = _clip(text.replaceAll('\n', ' '), 40);
  return McpToolOutcome(
    forAgent: '已在思维节点「${node.title}」的画布上放好方块：$clip。编号 ${block['id']}',
    forUser: '在思维节点「${node.title}」的画布上放了一块：「$clip」',
  );
}

Future<McpToolOutcome> _addMindNotes(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final rawItems = args['items'];
  if (rawItems is! List || rawItems.isEmpty) {
    return const McpToolOutcome(
      forAgent: 'items 需要是一组方块，每一项至少有 text。',
      forUser: '想一次写入多块内容，但没有给出内容',
      isError: true,
    );
  }
  final ids = <String>[];
  for (final raw in rawItems) {
    if (raw is String) {
      final text = raw.trim();
      if (text.isEmpty) continue;
      ids.add(_appendBlock(node, const {}, text)['id'] as String);
      continue;
    }
    if (raw is! Map) continue;
    final item = Map<String, dynamic>.from(raw);
    final text = _str(item, 'text');
    if (text.isEmpty) continue;
    ids.add(_appendBlock(node, item, text)['id'] as String);
  }
  if (ids.isEmpty) {
    return const McpToolOutcome(
      forAgent: '这组方块里没有可用的文字。',
      forUser: '想一次写入多块内容，但文字是空的',
      isError: true,
    );
  }
  await MindRepository.instance.update(node);
  return McpToolOutcome(
    forAgent: '已在思维节点「${node.title}」的画布上放好 ${ids.length} 个方块。编号：${ids.join('、')}',
    forUser: '在思维节点「${node.title}」的画布上放了 ${ids.length} 块内容',
  );
}

Future<McpToolOutcome> _updateMindBlock(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final blockId = _str(args, 'block_id');
  final index = node.canvasItems.indexWhere((raw) => (raw['id'] ?? '').toString() == blockId);
  if (index < 0) {
    return McpToolOutcome(
      forAgent: '思维节点「${node.title}」里没有编号为 $blockId 的方块。',
      forUser: '想修改画布上的一块内容，但没有找到它',
      isError: true,
    );
  }
  final block = Map<String, dynamic>.from(node.canvasItems[index]);
  if ((block['type'] ?? '').toString() == 'line') {
    return const McpToolOutcome(
      forAgent: '这个编号是一条连线，不能当方块修改。',
      forUser: '想修改方块，但找到的是一条连线',
      isError: true,
    );
  }
  final changes = <String>[];
  if (args.containsKey('text')) {
    block['text'] = _str(args, 'text');
    changes.add('文字已更新');
  }
  final x = _num(args, 'x');
  final y = _num(args, 'y');
  final width = _num(args, 'width');
  final height = _num(args, 'height');
  if (x != null) block['x'] = x;
  if (y != null) block['y'] = y;
  if (width != null) block['w'] = width.clamp(140.0, 900.0);
  if (height != null) block['h'] = height.clamp(50.0, 4000.0);
  if (x != null || y != null || width != null || height != null) {
    changes.add('位置或大小已调整');
  }
  if (changes.isEmpty) {
    return const McpToolOutcome(
      forAgent: '没有要修改的文字或位置。',
      forUser: '想修改画布上的一块内容，但没有说明改什么',
      isError: true,
    );
  }
  node.canvasItems[index] = block;
  await MindRepository.instance.update(node);
  return McpToolOutcome(
    forAgent: '已修改方块 $blockId：${changes.join('，')}。',
    forUser: '修改了思维节点「${node.title}」画布上的一块内容',
  );
}

Future<McpToolOutcome> _deleteMindBlock(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final blockId = _str(args, 'block_id');
  final before = node.canvasItems.length;
  node.canvasItems.removeWhere((raw) {
    final id = (raw['id'] ?? '').toString();
    if (id == blockId) return true;
    if ((raw['type'] ?? '').toString() != 'line') return false;
    return (raw['fromId'] ?? '').toString() == blockId || (raw['toId'] ?? '').toString() == blockId;
  });
  if (node.canvasItems.length == before) {
    return McpToolOutcome(
      forAgent: '思维节点「${node.title}」里没有编号为 $blockId 的方块。',
      forUser: '想删掉画布上的一块内容，但没有找到它',
      isError: true,
    );
  }
  await MindRepository.instance.update(node);
  return McpToolOutcome(
    forAgent: '已从思维节点「${node.title}」删掉方块 $blockId。',
    forUser: '从思维节点「${node.title}」的画布上删掉了一块内容',
  );
}

Future<McpToolOutcome> _createMindEdge(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final fromId = _str(args, 'from_id');
  final toId = _str(args, 'to_id');
  final from = _blockCenter(node, fromId);
  final to = _blockCenter(node, toId);
  if (from == null || to == null) {
    return const McpToolOutcome(
      forAgent: '连线的两端都要是这个节点里已有的方块编号。',
      forUser: '想在画布上连线，但没有找到两端的方块',
      isError: true,
    );
  }
  final dx = to.dx - from.dx;
  final dy = to.dy - from.dy;
  final len = sqrt(dx * dx + dy * dy);
  final ox = len == 0 ? 0.0 : -dy / len * 80;
  final oy = len == 0 ? -80.0 : dx / len * 80;
  final id = 'ln_${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
  node.canvasItems.add({
    'id': id,
    'type': 'line',
    'fromId': fromId,
    'toId': toId,
    'cx': (from.dx + to.dx) / 2 + ox,
    'cy': (from.dy + to.dy) / 2 + oy,
    'startArrow': false,
    'endArrow': true,
    'isDashed': false,
  });
  await MindRepository.instance.update(node);
  return McpToolOutcome(
    forAgent: '已把方块 $fromId 连到 $toId。连线编号 $id。',
    forUser: '在思维节点「${node.title}」的画布上连了一条线',
  );
}

Map<String, dynamic> _appendBlock(MindNode node, Map<String, dynamic> args, String text) {
  final givenX = _num(args, 'x');
  final givenY = _num(args, 'y');
  final size = _blockSize(text, _num(args, 'width'), _num(args, 'height'));
  var y = givenY;
  if (y == null) {
    var maxY = 24.0;
    for (final raw in node.canvasItems) {
      if ((raw['type'] ?? '').toString() == 'line') continue;
      final top = (raw['y'] as num?)?.toDouble() ?? 0;
      final h = (raw['h'] as num?)?.toDouble() ?? 50;
      if (top + h > maxY) maxY = top + h;
    }
    y = maxY + 28;
  }
  final block = <String, dynamic>{
    'id': 'blk_${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}_${node.canvasItems.length.toRadixString(16)}',
    'type': 'block',
    'x': givenX ?? 48.0,
    'y': y,
    'w': size.$1,
    'h': size.$2,
    'text': text,
  };
  node.canvasItems.add(block);
  return block;
}

(double, double) _blockSize(String text, double? width, double? height) {
  final wide = text.length > 80;
  final w = (width ?? (wide ? 480.0 : 420.0)).clamp(240.0, 900.0);
  if (height != null) return (w, height.clamp(72.0, 4000.0));
  final perLine = max(8, ((w - 20) / 14).floor());
  var lines = 0;
  for (final para in text.split('\n')) {
    final count = para.runes.length;
    lines += max(1, (count / perLine).ceil());
  }
  if (lines == 0) lines = 1;
  return (w, max(140.0, lines * 21.0 + 28.0).clamp(140.0, 4000.0));
}

double? _num(Map<String, dynamic> args, String key) {
  if (!args.containsKey(key) || args[key] == null) return null;
  final value = args[key];
  if (value is num) return value.toDouble();
  return double.tryParse('$value');
}

({double dx, double dy})? _blockCenter(MindNode node, String id) {
  for (final raw in node.canvasItems) {
    if ((raw['id'] ?? '').toString() != id) continue;
    if ((raw['type'] ?? '').toString() == 'line') return null;
    final x = (raw['x'] as num?)?.toDouble() ?? 0;
    final y = (raw['y'] as num?)?.toDouble() ?? 0;
    final w = (raw['w'] as num?)?.toDouble() ?? 200;
    final h = (raw['h'] as num?)?.toDouble() ?? 80;
    return (dx: x + w / 2, dy: y + h / 2);
  }
  return null;
}

Future<McpToolOutcome> _deleteMind(Map<String, dynamic> args) async {
  final hit = await _findMind(args);
  if (hit.error != null) return hit.error!;
  final node = hit.node!;
  final title = node.title;
  await MindRepository.instance.delete(node.id);
  return McpToolOutcome(
    forAgent: '已删除思维节点「$title」。',
    forUser: '删除了思维节点「$title」',
  );
}

Future<({MindNode? node, McpToolOutcome? error})> _findMind(
  Map<String, dynamic> args,
) async {
  final nodeId = _str(args, 'node_id');
  final title = _str(args, 'title');
  final repo = MindRepository.instance;
  await repo.ensureLoaded();
  if (nodeId.isNotEmpty) {
    final matches = repo.nodes.where((n) => n.id == nodeId).toList();
    if (matches.isEmpty) {
      return (
        node: null,
        error: McpToolOutcome(
          forAgent: '没有编号为 $nodeId 的思维节点。',
          forUser: '没有找到要操作的思维节点',
          isError: true,
        ),
      );
    }
    return (node: matches.single, error: null);
  }
  if (title.isEmpty) {
    return (
      node: null,
      error: const McpToolOutcome(
        forAgent: '需要思维节点的名字或编号。',
        forUser: '想操作思维节点，但没有给出名字',
        isError: true,
      ),
    );
  }
  final matches = repo.nodes.where((n) => n.title == title).toList();
  if (matches.isEmpty) {
    return (
      node: null,
      error: McpToolOutcome(
        forAgent: '没有叫「$title」的思维节点。',
        forUser: '没有找到叫「$title」的思维节点',
        isError: true,
      ),
    );
  }
  if (matches.length > 1) {
    final ids = matches.map((n) => n.id).join('、');
    return (
      node: null,
      error: McpToolOutcome(
        forAgent: '有多个叫「$title」的思维节点，请改用编号：$ids。',
        forUser: '有多个叫「$title」的思维节点，没有继续操作',
        isError: true,
      ),
    );
  }
  return (node: matches.single, error: null);
}

Future<McpToolOutcome> _listSchedule(Map<String, dynamic> args) async {
  await ScheduleEventStore.instance.ensureLoaded();
  final range = _dateRange(args);
  final events = ScheduleEventStore.instance.events.where((e) {
    for (var d = range.$1; !d.isAfter(range.$2); d = d.add(const Duration(days: 1))) {
      if (e.occursOn(d)) return true;
    }
    return false;
  }).toList()
    ..sort((a, b) => a.startTime.compareTo(b.startTime));
  final span = '${_md(range.$1)}到${_md(range.$2)}';
  if (events.isEmpty) {
    return McpToolOutcome(
      forAgent: '$span没有日程。',
      forUser: '查看了$span的日程，这几天没有安排',
    );
  }
  final lines = events.map((e) {
    return '${_when(e)} ${_clip(e.title, 40)}（编号 ${e.id}）';
  }).join('\n');
  return McpToolOutcome(
    forAgent: '$span共 ${events.length} 条日程：\n$lines',
    forUser: '查看了$span的日程，共 ${events.length} 条',
  );
}

Future<McpToolOutcome> _createSchedule(Map<String, dynamic> args) async {
  final title = _str(args, 'title');
  final badTime = _timeFormatError(args, const ['start_time', 'end_time']);
  if (badTime != null) return badTime;
  final start = _parseTime(args['start_time']);
  final end = _parseTime(args['end_time']);
  if (title.isEmpty) {
    return const McpToolOutcome(
      forAgent: '新建日程需要标题。',
      forUser: '想新建日程，但没有标题',
      isError: true,
    );
  }
  if (start == null || end == null) {
    return const McpToolOutcome(
      forAgent: '新建日程需要开始时间和结束时间，格式如 2026-12-08T09:00:00。',
      forUser: '想新建日程，但没有写完整的时间',
      isError: true,
    );
  }
  if (end.isBefore(start)) {
    return const McpToolOutcome(
      forAgent: '结束时间早于开始时间。',
      forUser: '想新建日程，但结束时间早于开始时间',
      isError: true,
    );
  }
  await ScheduleEventStore.instance.ensureLoaded();
  final reminder = args.containsKey('reminder_minutes')
      ? int.tryParse('${args['reminder_minutes']}')
      : 15;
  final ev = ScheduleEvent(
    id: 'evt_${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}${Random().nextInt(0xfff).toRadixString(16)}',
    title: title,
    startTime: start,
    endTime: end,
    isAllDay: args['is_all_day'] == true,
    location: _emptyToNull(_str(args, 'location')),
    reminderMinutes: reminder,
    essence: _emptyToNull(_str(args, 'essence')),
  );
  ScheduleEventStore.instance.add(ev);
  await ScheduleReminderService.instance.upsertEvent(ev);
  final when = _when(ev);
  final place = (ev.location ?? '').trim().isEmpty ? '' : '，地点「${ev.location}」';
  final remind = ev.reminderMinutes == null ? '' : '，提前 ${ev.reminderMinutes} 分钟提醒';
  return McpToolOutcome(
    forAgent: '已新建日程「${ev.title}」，$when$place$remind。编号 ${ev.id}',
    forUser: '新建了日程「${ev.title}」，$when$place$remind',
  );
}

Future<McpToolOutcome> _updateSchedule(Map<String, dynamic> args) async {
  final found = await _findEvent(args);
  if (found.error != null) return found.error!;
  final ev = found.event!;
  if (ev.id.startsWith('mind_block_')) {
    return const McpToolOutcome(
      forAgent: '这条是思维白板带出来的提醒，请改白板，不要直接改这条日程。',
      forUser: '想修改一条由思维白板生成的提醒，已停下来',
      isError: true,
    );
  }
  final changes = <String>[];
  final newTitle = _str(args, 'new_title');
  if (newTitle.isNotEmpty && newTitle != ev.title) {
    changes.add('标题改为「$newTitle」');
    ev.title = newTitle;
  }
  final badTime = _timeFormatError(args, const ['start_time', 'end_time']);
  if (badTime != null) return badTime;
  final start = _parseTime(args['start_time']);
  final end = _parseTime(args['end_time']);
  if (start != null) ev.startTime = start;
  if (end != null) ev.endTime = end;
  if (start != null || end != null) changes.add('时间改为${_when(ev)}');
  if (args.containsKey('is_all_day')) {
    ev.isAllDay = args['is_all_day'] == true;
  }
  if (args.containsKey('location')) {
    ev.location = _emptyToNull(_str(args, 'location'));
    changes.add((ev.location ?? '').isEmpty ? '清空了地点' : '地点改为「${ev.location}」');
  }
  if (args.containsKey('reminder_minutes')) {
    ev.reminderMinutes = int.tryParse('${args['reminder_minutes']}');
    changes.add(ev.reminderMinutes == null ? '取消了提醒' : '改为提前 ${ev.reminderMinutes} 分钟提醒');
  }
  if (args.containsKey('essence')) {
    ev.essence = _emptyToNull(_str(args, 'essence'));
    changes.add('更新了要义');
  }
  if (changes.isEmpty) {
    return McpToolOutcome(
      forAgent: '没有要修改的内容。',
      forUser: '想修改日程「${ev.title}」，但没有说明改什么',
      isError: true,
    );
  }
  if (ev.endTime.isBefore(ev.startTime)) {
    return const McpToolOutcome(
      forAgent: '结束时间早于开始时间，没有保存。',
      forUser: '想修改日程，但结束时间早于开始时间',
      isError: true,
    );
  }
  ScheduleEventStore.instance.addOrUpdate(ev);
  await ScheduleReminderService.instance.upsertEvent(ev);
  final detail = changes.join('，');
  return McpToolOutcome(
    forAgent: '已修改日程「${ev.title}」：$detail。编号 ${ev.id}',
    forUser: '修改了日程「${ev.title}」，$detail',
  );
}

Future<McpToolOutcome> _deleteSchedule(Map<String, dynamic> args) async {
  final found = await _findEvent(args);
  if (found.error != null) return found.error!;
  final ev = found.event!;
  if (ev.id.startsWith('mind_block_')) {
    return const McpToolOutcome(
      forAgent: '这条是思维白板带出来的提醒，请在白板里清除，不要直接删除。',
      forUser: '想删除一条由思维白板生成的提醒，已停下来',
      isError: true,
    );
  }
  final title = ev.title;
  ScheduleEventStore.instance.removeById(ev.id);
  return McpToolOutcome(
    forAgent: '已删除日程「$title」。',
    forUser: '删除了日程「$title」',
  );
}

Future<({ScheduleEvent? event, McpToolOutcome? error})> _findEvent(
  Map<String, dynamic> args,
) async {
  await ScheduleEventStore.instance.ensureLoaded();
  final events = ScheduleEventStore.instance.events;
  final id = _str(args, 'event_id');
  if (id.isNotEmpty) {
    for (final e in events) {
      if (e.id == id) return (event: e, error: null);
    }
    return (
      event: null,
      error: const McpToolOutcome(
        forAgent: '没有找到这条日程，可能已经删除。',
        forUser: '没有找到要操作的日程',
        isError: true,
      ),
    );
  }
  final title = _str(args, 'title');
  if (title.isEmpty) {
    return (
      event: null,
      error: const McpToolOutcome(
        forAgent: '请提供日程编号或标题。',
        forUser: '想操作日程，但没有说明是哪一条',
        isError: true,
      ),
    );
  }
  final matches = events.where((e) => e.title == title).toList();
  if (matches.isEmpty) {
    return (
      event: null,
      error: McpToolOutcome(
        forAgent: '没有标题为「$title」的日程。',
        forUser: '没有找到叫「$title」的日程',
        isError: true,
      ),
    );
  }
  if (matches.length > 1) {
    return (
      event: null,
      error: McpToolOutcome(
        forAgent: '有多条叫「$title」的日程，请改用编号。',
        forUser: '有多条叫「$title」的日程，没有继续操作',
        isError: true,
      ),
    );
  }
  return (event: matches.single, error: null);
}

McpToolOutcome _listDevices() {
  final devices = TransferDeviceHub.fresh;
  if (devices.isEmpty) {
    return const McpToolOutcome(
      forAgent: '附近还没有希比设备。请先打开希比的传输页面，等对方出现后再试。',
      forUser: '查看了附近设备，传输页还没有发现可以发送的希比',
    );
  }
  final lines = devices.map((d) => '「${d.name}」（${_platformName(d)}）').join('、');
  return McpToolOutcome(
    forAgent: '附近有 ${devices.length} 台希比：$lines。发送时 device 填名字。',
    forUser: '查看了附近设备，有 ${devices.length} 台希比',
  );
}

Future<McpToolOutcome> _sendText(Map<String, dynamic> args) async {
  final text = _str(args, 'text');
  if (text.isEmpty) {
    return const McpToolOutcome(
      forAgent: '要发送的文字是空的。',
      forUser: '想发送文字，但内容是空的',
      isError: true,
    );
  }
  final device = _matchDevice(_str(args, 'device'));
  if (device.error != null) return device.error!;
  final target = device.device!;
  try {
    await TransferClient.sendText(target, text);
  } catch (e) {
    return McpToolOutcome(
      forAgent: '没有发给「${target.name}」：${_plainError(e)}',
      forUser: '想给「${target.name}」发一段文字，没有成功',
      isError: true,
    );
  }
  return McpToolOutcome(
    forAgent: '已把文字发给「${target.name}」。',
    forUser: '给「${target.name}」发了一段文字：「${_clip(text.replaceAll('\n', ' '), 40)}」',
  );
}

Future<McpToolOutcome> _sendFile(Map<String, dynamic> args) async {
  final path = _str(args, 'path');
  final name = path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).lastOrNull ?? '';
  if (path.isEmpty || name.isEmpty || !await File(path).exists()) {
    return McpToolOutcome(
      forAgent: '本机没有这个文件：$path',
      forUser: name.isEmpty ? '想发送文件，但没有找到这个文件' : '想发送文件「$name」，但没有找到',
      isError: true,
    );
  }
  final device = _matchDevice(_str(args, 'device'));
  if (device.error != null) return device.error!;
  final target = device.device!;
  try {
    await TransferClient.sendFile(target, path);
  } catch (e) {
    return McpToolOutcome(
      forAgent: '文件「$name」没有发给「${target.name}」：${_plainError(e)}',
      forUser: '想把「$name」发给「${target.name}」，没有成功',
      isError: true,
    );
  }
  return McpToolOutcome(
    forAgent: '已把文件「$name」发给「${target.name}」。',
    forUser: '把文件「$name」发给了「${target.name}」',
  );
}

Future<McpToolOutcome> _listReceived() async {
  final dir = await TransferSavePath.getSaveDirectory();
  if (!await dir.exists()) {
    return const McpToolOutcome(
      forAgent: '接收文件夹还不存在。',
      forUser: '查看了收到的文件，目前还没有',
    );
  }
  final files = <File>[];
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is File) files.add(entity);
  }
  files.sort((a, b) {
    final am = a.statSync().modified;
    final bm = b.statSync().modified;
    return bm.compareTo(am);
  });
  if (files.isEmpty) {
    return const McpToolOutcome(
      forAgent: '接收文件夹里还没有文件。',
      forUser: '查看了收到的文件，目前还没有',
    );
  }
  final shown = files.take(30);
  final lines = shown.map((f) {
    final stat = f.statSync();
    final name = f.uri.pathSegments.where((s) => s.isNotEmpty).last;
    return '${_md(stat.modified)} ${_hm(stat.modified)} ${_humanSize(stat.size)} $name';
  }).join('\n');
  final more = files.length > 30 ? '\n还有 ${files.length - 30} 个更早的文件没有列出。' : '';
  return McpToolOutcome(
    forAgent: '接收文件夹 ${dir.path} 里最近的文件：\n$lines$more',
    forUser: '查看了收到的文件，共 ${files.length} 个',
  );
}

Future<McpToolOutcome> _getFolder() async {
  final dir = await TransferSavePath.getSaveDirectory();
  return McpToolOutcome(
    forAgent: '文件接收位置是 ${dir.path}',
    forUser: '查看了文件接收位置',
  );
}

Future<McpToolOutcome> _setFolder(Map<String, dynamic> args) async {
  final path = _str(args, 'path');
  if (path.isEmpty) {
    return const McpToolOutcome(
      forAgent: '需要文件夹路径。',
      forUser: '想更改接收位置，但没有给出文件夹',
      isError: true,
    );
  }
  try {
    final dir = Directory(path);
    if (!await dir.exists()) await dir.create(recursive: true);
    await TransferSavePath.setPath(dir.path);
  } catch (e) {
    return McpToolOutcome(
      forAgent: '这个文件夹用不了：${_plainError(e)}',
      forUser: '想更改文件接收位置，没有成功',
      isError: true,
    );
  }
  final saved = await TransferSavePath.getSaveDirectory();
  return McpToolOutcome(
    forAgent: '文件接收位置已改为 ${saved.path}',
    forUser: '把文件接收位置改成了「${saved.path}」',
  );
}

McpToolOutcome _profile() {
  final user = AuthRepository.instance.currentUser;
  if (user == null) {
    return const McpToolOutcome(
      forAgent: '还没有登录。希比版本 $kAppDisplayVersion。',
      forUser: '查看了「我的」，当前还没有登录',
    );
  }
  final kind = user.isGitHub ? 'GitHub' : (user.isLocal ? '本地账号' : '账号');
  final who = user.isGitHub && (user.githubLogin ?? '').isNotEmpty
      ? '@${user.githubLogin}'
      : user.displayName;
  return McpToolOutcome(
    forAgent:
        '当前是$kind，显示名「$who」，账号编号 ${user.userId}。这一路和正在使用的界面是同一个账号。希比版本 $kAppDisplayVersion。',
    forUser: '查看了「我的」，当前是$kind「$who」',
  );
}

Future<McpToolOutcome> _setName(Map<String, dynamic> args) async {
  final name = _str(args, 'name');
  if (name.isEmpty) {
    return const McpToolOutcome(
      forAgent: '用户名不能为空。',
      forUser: '想修改「我的」里的名字，但名字是空的',
      isError: true,
    );
  }
  if (AuthRepository.instance.currentUser == null) {
    return const McpToolOutcome(
      forAgent: '还没有登录，不能改名字。',
      forUser: '想修改「我的」里的名字，但还没有登录',
      isError: true,
    );
  }
  await AuthRepository.instance.updateProfile(nickname: name);
  return McpToolOutcome(
    forAgent: '已把用户名改为「$name」。',
    forUser: '把「我的」里的名字改成了「$name」',
  );
}

({TransferDevice? device, McpToolOutcome? error}) _matchDevice(String name) {
  final devices = TransferDeviceHub.fresh;
  if (name.isEmpty) {
    return (
      device: null,
      error: const McpToolOutcome(
        forAgent: '需要对方设备的名字。可以先查看附近设备。',
        forUser: '想发送，但没有说明发给哪一台',
        isError: true,
      ),
    );
  }
  if (devices.isEmpty) {
    return (
      device: null,
      error: const McpToolOutcome(
        forAgent: '附近没有设备。请先打开希比的传输页面，等对方出现。',
        forUser: '想发送，但附近还没有可连接的希比',
        isError: true,
      ),
    );
  }
  final exact = devices.where((d) => d.name == name).toList();
  final picked = exact.isNotEmpty
      ? exact
      : devices.where((d) => d.name.toLowerCase() == name.toLowerCase()).toList();
  if (picked.isEmpty) {
    final names = devices.map((d) => d.name).join('、');
    return (
      device: null,
      error: McpToolOutcome(
        forAgent: '附近没有叫「$name」的设备。现在能看到：$names',
        forUser: '想发给「$name」，但附近没有这台设备',
        isError: true,
      ),
    );
  }
  if (picked.length > 1) {
    return (
      device: null,
      error: McpToolOutcome(
        forAgent: '有多台叫「$name」的设备，无法确定发给哪一台。',
        forUser: '附近有多台叫「$name」的设备，没有发送',
        isError: true,
      ),
    );
  }
  return (device: picked.single, error: null);
}

(DateTime, DateTime) _dateRange(Map<String, dynamic> args) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final start = _parseDay(_str(args, 'start_date'));
  final end = _parseDay(_str(args, 'end_date'));
  if (start != null && end != null) {
    return start.isAfter(end) ? (end, start) : (start, end);
  }
  return (today, today.add(const Duration(days: 6)));
}

DateTime? _parseDay(String raw) {
  if (raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

DateTime? _parseTime(Object? raw) {
  final text = (raw ?? '').toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}

McpToolOutcome? _timeFormatError(Map<String, dynamic> args, List<String> keys) {
  for (final key in keys) {
    if (!args.containsKey(key) || args[key] == null) continue;
    final text = args[key].toString().trim();
    if (text.isEmpty || DateTime.tryParse(text) != null) continue;
    return McpToolOutcome(
      forAgent: '时间格式无法解析：「$text」。请用 2026-12-08T09:00:00。',
      forUser: '想写日程，但时间格式读不懂',
      isError: true,
    );
  }
  return null;
}

String _when(ScheduleEvent e) {
  if (e.isAllDay) return '${_md(e.startTime)}全天';
  final sameDay = e.startTime.year == e.endTime.year &&
      e.startTime.month == e.endTime.month &&
      e.startTime.day == e.endTime.day;
  if (sameDay) return '${_md(e.startTime)} ${_hm(e.startTime)}到${_hm(e.endTime)}';
  return '${_md(e.startTime)} ${_hm(e.startTime)}到${_md(e.endTime)} ${_hm(e.endTime)}';
}

String _md(DateTime t) => '${t.month}月${t.day}日';

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _str(Map<String, dynamic> args, String key) => (args[key] ?? '').toString().trim();

String? _emptyToNull(String value) => value.isEmpty ? null : value;

String _clip(String text, int max) {
  final t = text.trim();
  if (t.length <= max) return t;
  return '${t.substring(0, max)}…';
}

String _humanSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _platformName(TransferDevice d) {
  switch (d.platform?.toLowerCase()) {
    case 'windows':
      return '电脑';
    case 'android':
      return '安卓';
    case 'ios':
      return 'iPhone';
    case 'ipad':
      return 'iPad';
    default:
      return '设备';
  }
}

String _plainError(Object error) {
  final text = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
  if (text.length <= 80) return text;
  return '${text.substring(0, 80)}…';
}
