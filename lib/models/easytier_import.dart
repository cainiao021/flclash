import 'package:yaml/yaml.dart';

const defaultEasyTierPublicPeer = 'tcp://public.easytier.cn:11010';

String normalizeEasyTierPeer(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.contains('://')) {
    return trimmed;
  }
  return 'tcp://$trimmed';
}

/// Parses an `easytier-core` CLI command, an EasyTier TOML config, or a
/// Clash YAML proxy snippet into a Clash `type: easytier` proxy definition.
/// Returns `null` if no EasyTier settings are recognized.
Map<String, dynamic>? parseEasyTierInput(
  String input, {
  String? fallbackName,
}) {
  final text = input.trim();
  if (text.isEmpty) {
    return null;
  }
  final parsed = _tryParseCli(text) ?? _tryParseToml(text) ?? _tryParseYaml(text);
  if (parsed == null) {
    return null;
  }
  final result = <String, dynamic>{
    if (fallbackName != null && fallbackName.isNotEmpty) 'name': fallbackName,
    'type': 'easytier',
    'udp': true,
    ...parsed,
  };
  final ipv4 = result['ipv4']?.toString().trim() ?? '';
  if (ipv4.isNotEmpty) {
    result.remove('dhcp');
  } else if (!result.containsKey('dhcp')) {
    result['dhcp'] = true;
  }
  return result;
}

Map<String, dynamic>? _tryParseCli(String text) {
  final normalized = text.replaceAll(RegExp(r'\\\r?\n'), ' ');
  final tokens = _tokenizeShell(normalized);
  if (tokens.isEmpty) {
    return null;
  }
  final looksLikeCli =
      tokens.first.contains('easytier') ||
      tokens.any(
        (token) =>
            token.startsWith('--network-name') ||
            token.startsWith('--network-secret') ||
            token == '-p' ||
            token == '--peers' ||
            token.startsWith('--peers=') ||
            token == '-d' ||
            token == '--dhcp',
      );
  if (!looksLikeCli) {
    return null;
  }

  final result = <String, dynamic>{};
  final peers = <String>[];
  final listeners = <String>[];
  final exitNodes = <String>[];
  final proxyNetworks = <String>[];

  var index = tokens.first.contains('easytier') ? 1 : 0;
  String? takeValue(String token) {
    final eq = token.indexOf('=');
    if (eq >= 0) {
      return token.substring(eq + 1);
    }
    if (index + 1 < tokens.length && !tokens[index + 1].startsWith('-')) {
      index++;
      return tokens[index];
    }
    return null;
  }

  void takeListValues(String token, List<String> target, {bool isPeer = false}) {
    final eq = token.indexOf('=');
    if (eq >= 0) {
      for (final item in token.substring(eq + 1).split(',')) {
        final v = isPeer ? normalizeEasyTierPeer(item) : item.trim();
        if (v.isNotEmpty) target.add(v);
      }
      return;
    }
    while (index + 1 < tokens.length && !tokens[index + 1].startsWith('-')) {
      index++;
      for (final item in tokens[index].split(',')) {
        final v = isPeer ? normalizeEasyTierPeer(item) : item.trim();
        if (v.isNotEmpty) target.add(v);
      }
    }
  }

  for (; index < tokens.length; index++) {
    final token = tokens[index];
    final key = token.contains('=') ? token.substring(0, token.indexOf('=')) : token;
    switch (key) {
      case '--network-name':
        if (takeValue(token) case final v? when v.isNotEmpty) {
          result['network-name'] = v;
        }
      case '--network-secret':
        if (takeValue(token) case final v? when v.isNotEmpty) {
          result['network-secret'] = v;
        }
      case '-i' || '--ipv4':
        if (takeValue(token) case final v? when v.isNotEmpty) {
          result['ipv4'] = v;
          result.remove('dhcp');
        }
      case '-d' || '--dhcp':
        result['dhcp'] = true;
      case '--hostname':
        if (takeValue(token) case final v? when v.isNotEmpty) {
          result['hostname'] = v;
        }
      case '-p' || '--peers':
        takeListValues(token, peers, isPeer: true);
      case '-l' || '--listeners':
        takeListValues(token, listeners);
      case '--no-listener':
        result['no-listener'] = true;
      case '--exit-nodes':
        takeListValues(token, exitNodes);
      case '-n' || '--proxy-networks':
        takeListValues(token, proxyNetworks);
      case '--private-mode':
        result['private-mode'] = _parseBoolArg(token, defaultValue: true);
      case '--enable-encryption':
        result['enable-encryption'] = _parseBoolArg(token, defaultValue: true);
      case '--disable-encryption':
        result['enable-encryption'] = false;
      case '--encryption-algorithm':
        if (takeValue(token) case final v? when v.isNotEmpty) {
          result['encryption-algorithm'] = v;
        }
      case '--latency-first':
        result['latency-first'] = _parseBoolArg(token, defaultValue: true);
      case '--disable-p2p':
        result['disable-p2p'] = _parseBoolArg(token, defaultValue: true);
      case '--enable-kcp-proxy':
        result['enable-kcp-proxy'] = _parseBoolArg(token, defaultValue: true);
      case '--accept-dns':
        result['accept-dns'] = _parseBoolArg(token, defaultValue: true);
      case '--mtu':
        if (takeValue(token) case final v?) {
          final parsed = int.tryParse(v);
          if (parsed != null) result['mtu'] = parsed;
        }
    }
  }

  if (peers.isNotEmpty) result['peers'] = peers.toSet().toList();
  if (listeners.isNotEmpty) result['listeners'] = listeners.toSet().toList();
  if (exitNodes.isNotEmpty) result['exit-nodes'] = exitNodes.toSet().toList();
  if (proxyNetworks.isNotEmpty) {
    result['proxy-networks'] = proxyNetworks.toSet().toList();
  }
  return _hasEasyTierData(result) ? result : null;
}

bool _parseBoolArg(String token, {required bool defaultValue}) {
  final eq = token.indexOf('=');
  if (eq < 0) return defaultValue;
  final raw = token.substring(eq + 1).trim().toLowerCase();
  return raw == 'true' || raw == '1' || raw == 'yes';
}

List<String> _tokenizeShell(String input) {
  final tokens = <String>[];
  final buffer = StringBuffer();
  String? quote;
  var escaped = false;
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (escaped) {
      buffer.write(ch);
      escaped = false;
      continue;
    }
    if (ch == r'\' && quote != "'") {
      escaped = true;
      continue;
    }
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else {
        buffer.write(ch);
      }
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
      continue;
    }
    if (ch.trim().isEmpty) {
      if (buffer.isNotEmpty) {
        tokens.add(buffer.toString());
        buffer.clear();
      }
      continue;
    }
    buffer.write(ch);
  }
  if (buffer.isNotEmpty) {
    tokens.add(buffer.toString());
  }
  return tokens;
}

Map<String, dynamic>? _tryParseToml(String text) {
  if (!text.contains('=')) {
    return null;
  }
  final result = <String, dynamic>{};
  final peers = <String>[];
  final listeners = <String>[];
  final exitNodes = <String>[];
  final proxyNetworks = <String>[];
  var section = '';

  for (final rawLine in text.split('\n')) {
    final line = _stripTomlComment(rawLine).trim();
    if (line.isEmpty) continue;
    if (line.startsWith('[[') && line.endsWith(']]')) {
      section = line.substring(2, line.length - 2).trim();
      continue;
    }
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.substring(1, line.length - 1).trim();
      continue;
    }
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim().replaceAll('_', '-');
    final rawValue = line.substring(eq + 1).trim();

    if (section == 'peer' && key == 'uri') {
      final v = normalizeEasyTierPeer(_unquote(rawValue));
      if (v.isNotEmpty) peers.add(v);
      continue;
    }
    if (section == 'proxy_network' && key == 'cidr') {
      final v = _unquote(rawValue);
      if (v.isNotEmpty) proxyNetworks.add(v);
      continue;
    }

    switch (key) {
      case 'network-name' ||
          'network-secret' ||
          'ipv4' ||
          'hostname' ||
          'encryption-algorithm':
        final v = _unquote(rawValue);
        if (v.isNotEmpty) result[key] = v;
      case 'dhcp' ||
          'no-listener' ||
          'private-mode' ||
          'enable-encryption' ||
          'latency-first' ||
          'disable-p2p' ||
          'enable-kcp-proxy' ||
          'accept-dns':
        if (rawValue == 'true' || rawValue == 'false') {
          result[key] = rawValue == 'true';
        }
      case 'mtu':
        final parsed = int.tryParse(rawValue);
        if (parsed != null) result['mtu'] = parsed;
      case 'peers':
        peers.addAll(_parseTomlList(rawValue).map(normalizeEasyTierPeer));
      case 'listeners':
        listeners.addAll(_parseTomlList(rawValue));
      case 'exit-nodes':
        exitNodes.addAll(_parseTomlList(rawValue));
      case 'proxy-networks':
        proxyNetworks.addAll(_parseTomlList(rawValue));
    }
  }

  if (peers.isNotEmpty) result['peers'] = peers.toSet().toList();
  if (listeners.isNotEmpty) result['listeners'] = listeners.toSet().toList();
  if (exitNodes.isNotEmpty) result['exit-nodes'] = exitNodes.toSet().toList();
  if (proxyNetworks.isNotEmpty) {
    result['proxy-networks'] = proxyNetworks.toSet().toList();
  }
  return _hasEasyTierData(result) ? result : null;
}

Map<String, dynamic>? _tryParseYaml(String text) {
  try {
    final doc = loadYaml(text);
    if (doc is! YamlMap) return null;
    final map = <String, dynamic>{};
    for (final entry in doc.entries) {
      final key = entry.key.toString().replaceAll('_', '-');
      final value = entry.value;
      if (value is YamlList) {
        final items = [for (final item in value) item.toString().trim()]
            .where((item) => item.isNotEmpty)
            .toList();
        map[key] = key == 'peers'
            ? items.map(normalizeEasyTierPeer).toList()
            : items;
      } else if (value != null) {
        map[key] = value;
      }
    }
    return _hasEasyTierData(map) ? map : null;
  } catch (_) {
    return null;
  }
}

bool _hasEasyTierData(Map<String, dynamic> map) =>
    map.containsKey('network-name') ||
    map.containsKey('network-secret') ||
    map.containsKey('peers') ||
    map.containsKey('listeners');

String _stripTomlComment(String line) {
  String? quote;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == quote) quote = null;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '#') {
      return line.substring(0, i);
    }
  }
  return line;
}

String _unquote(String value) {
  final trimmed = value.trim();
  if (trimmed.length >= 2 &&
      ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
          (trimmed.startsWith("'") && trimmed.endsWith("'")))) {
    return trimmed.substring(1, trimmed.length - 1);
  }
  return trimmed;
}

List<String> _parseTomlList(String raw) {
  final trimmed = raw.trim();
  if (!trimmed.startsWith('[') || !trimmed.endsWith(']')) {
    final single = _unquote(trimmed);
    return single.isEmpty ? const [] : [single];
  }
  final inner = trimmed.substring(1, trimmed.length - 1).trim();
  if (inner.isEmpty) return const [];
  return inner
      .split(',')
      .map(_unquote)
      .where((item) => item.isNotEmpty)
      .toList();
}
