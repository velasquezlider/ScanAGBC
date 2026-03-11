import '../models/scanned_ficha_data.dart';

ScannedFichaData parseScannedFichaData(Map<String, String> payload) {
  final barcodeText = payload['barcodeText'] ?? '';
  final ocrText = payload['ocrText'] ?? '';

  if (ocrText.trim().isEmpty) {
    return ScannedFichaData(
      barcode: _firstLine(barcodeText),
      nombre: '',
      direccion: '',
      telefono: '',
      ocrRaw: '',
      ocrTokens: const [],
    );
  }

  final lines = ocrText
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  final nombre =
          _sanitizeNameCandidate(
            _extractByLabel(
              lines,
              labels: const ['nombre', 'destinatario', 'cliente'],
            ),
          ) ??
      extractLikelyName(lines) ??
      '';
  final nombreFinal = _sanitizeNameCandidate(nombre) ?? '';

  final direccion =
          _extractByLabel(
            lines,
            labels: const ['direccion', 'dirección', 'domicilio'],
          ) ??
      _extractLikelyAddress(lines) ??
      '';

  final telefono = extractPhone(lines.join(' ')) ?? '';

  return ScannedFichaData(
    barcode: _firstLine(barcodeText),
    nombre: nombreFinal,
    direccion: direccion,
    telefono: telefono,
    ocrRaw: ocrText,
    ocrTokens: _parseOcrTokens(ocrText),
  );
}

List<String> _parseOcrTokens(String raw) {
  return raw
      .split(RegExp(r'\s+'))
      .map(
        (token) => token.trim().replaceAll(RegExp(r'^[^\w+]+|[^\w]+$'), ''),
      )
      .where((token) => token.isNotEmpty)
      .take(300)
      .toList(growable: false);
}

String _firstLine(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return '';
  return trimmed.split('\n').first.trim();
}

String? _extractByLabel(List<String> lines, {required List<String> labels}) {
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final lower = line.toLowerCase();
    for (final label in labels) {
      if (!lower.contains(label)) continue;
      if (_isLikelyLabelOnlyLine(line, label) && i + 1 < lines.length) {
        final nextLine = lines[i + 1].trim();
        if (nextLine.isNotEmpty) return nextLine;
      }
      if (line.contains(':')) {
        final parts = line.split(':');
        if (parts.length > 1) {
          final value = parts.sublist(1).join(':').trim();
          if (value.isNotEmpty) return value;
        }
      }
      final replaced = line
          .replaceAll(RegExp('(?i)$label'), '')
          .replaceAll('-', ' ')
          .trim();
      if (replaced.isNotEmpty) return replaced;
    }
  }
  return null;
}

bool _isLikelyLabelOnlyLine(String line, String label) {
  final normalizedLine = _normalizeText(
    line.replaceAll(RegExp(r'[:\-\s]+'), ''),
  );
  final normalizedLabel = _normalizeText(label);
  return normalizedLine == normalizedLabel;
}

String? extractLikelyName(List<String> lines) {
  var bestScore = -999;
  String? bestLine;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final score = _scoreNameCandidate(
      line: line,
      lineIndex: i,
      totalLines: lines.length,
    );
    if (score > bestScore) {
      bestScore = score;
      bestLine = line;
    }
  }

  if (bestLine == null || bestScore < 3) return null;
  if (_isBoliviaDepartmentLine(bestLine)) return null;
  return bestLine;
}

int _scoreNameCandidate({
  required String line,
  required int lineIndex,
  required int totalLines,
}) {
  final lower = line.toLowerCase();
  final normalized = _normalizeText(lower);

  if (lower.length < 6 || lower.length > 60) return -20;
  if (RegExp(r'\d').hasMatch(line)) return -20;
  if (_normalizedContainsAny(lower, _nameContextStopwords)) return -12;
  if (_isBoliviaDepartmentLine(line) || _containsBoliviaDepartmentMention(line)) {
    return -40;
  }

  final words = _tokenizeWords(line);
  if (words.isEmpty) return -20;
  if (words.length == 1 || words.length > 5) return -8;

  var score = 0;
  if (words.length >= 2 && words.length <= 4) {
    score += 5;
  } else {
    score += 1;
  }

  for (final word in words) {
    if (word.length < 2) {
      score -= 2;
      continue;
    }
    final startsUpper = RegExp(r'^[A-ZÁÉÍÓÚÜÑ]').hasMatch(word);
    final allUpper = word == word.toUpperCase();
    if (startsUpper || allUpper) score += 1;
  }

  final lettersOnly = line.replaceAll(RegExp(r'[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]'), '');
  if (lettersOnly.length >= 6 && lettersOnly == lettersOnly.toUpperCase()) {
    score -= 5;
  }

  if (normalized.contains('ficha tecnica') ||
      normalized.contains('datos basicos') ||
      normalized.contains('informacion basica')) {
    score -= 8;
  }

  final topHalfLimit = (totalLines * 0.55).ceil();
  if (lineIndex <= topHalfLimit) {
    score += 1;
  } else {
    score -= 1;
  }

  return score;
}

String? _sanitizeNameCandidate(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  if (_isBoliviaDepartmentLine(trimmed) || _containsBoliviaDepartmentMention(trimmed)) {
    return null;
  }
  return trimmed;
}

List<String> _tokenizeWords(String line) {
  return line
      .split(RegExp(r'\s+'))
      .map((part) => part.replaceAll(RegExp(r'[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]'), ''))
      .where((part) => part.isNotEmpty)
      .toList();
}

bool _normalizedContainsAny(String text, List<String> needles) {
  final normalized = _normalizeText(text);
  final tokens = normalized.split(RegExp(r'[^a-z0-9]+')).toSet();

  for (final needle in needles) {
    if (needle.contains(' ')) {
      if (normalized.contains(needle)) return true;
      continue;
    }
    if (tokens.contains(needle)) return true;
  }
  return false;
}

bool _isBoliviaDepartmentLine(String text) {
  final normalized = _normalizeText(text).trim();
  if (normalized.isEmpty) return false;

  final normalizedCompact = normalized.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  if (normalizedCompact.isEmpty) return false;

  if (_boliviaDepartmentAbbreviations.contains(normalizedCompact)) {
    return true;
  }

  for (final department in _boliviaDepartments) {
    if (normalizedCompact == department) return true;
  }

  final hasDepartmentContext = _departmentContextWords.any(
    (word) => RegExp('(^|\\s)$word(\\s|\$)').hasMatch(normalizedCompact),
  );
  if (hasDepartmentContext) {
    for (final department in _boliviaDepartments) {
      if (RegExp('(^|\\s)${RegExp.escape(department)}(\\s|\$)')
          .hasMatch(normalizedCompact)) {
        return true;
      }
    }
  }

  final words = normalizedCompact.split(RegExp(r'\s+'));
  if (words.length <= 3) {
    for (final department in _boliviaDepartments) {
      if (RegExp('(^|\\s)${RegExp.escape(department)}(\\s|\$)')
          .hasMatch(normalizedCompact)) {
        return true;
      }
    }
  }
  return false;
}

bool _containsBoliviaDepartmentMention(String text) {
  final normalized = _normalizeText(text);
  final compact = normalized.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  if (compact.isEmpty) return false;

  if (_boliviaDepartmentAbbreviations.contains(compact)) return true;

  for (final department in _boliviaDepartments) {
    if (RegExp('(^|\\s)${RegExp.escape(department)}(\\s|\$)')
        .hasMatch(compact)) {
      return true;
    }
  }
  return false;
}

String _normalizeText(String text) {
  return text
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');
}

String? _extractLikelyAddress(List<String> lines) {
  for (final line in lines) {
    final lower = line.toLowerCase();
    if (lower.contains('av') ||
        lower.contains('avenida') ||
        lower.contains('calle') ||
        lower.contains('zona') ||
        lower.contains('barrio') ||
        lower.contains('nro') ||
        lower.contains('#')) {
      return line;
    }
  }
  return null;
}

String? extractPhone(String text) {
  final match = RegExp(r'(\\+?591[\\s-]?)?(\\d[\\s-]?){7,8}').firstMatch(text);
  if (match == null) return null;
  final raw = match.group(0) ?? '';
  final digits = raw.replaceAll(RegExp(r'\\D'), '');
  if (digits.length < 7) return null;
  return digits;
}

const List<String> _nameContextStopwords = [
  'nombre',
  'destinatario',
  'cliente',
  'ficha',
  'tecnica',
  'ficha tecnica',
  'informacion',
  'datos',
  'basicos',
  'direccion',
  'domicilio',
  'calle',
  'avenida',
  'av ',
  'zona',
  'barrio',
  'nro',
  'numero',
  'telefono',
  'celular',
  'whatsapp',
  'factura',
  'codigo',
  'cod',
  'detalle',
  'producto',
  'cantidad',
  'precio',
  'total',
  'nit',
  'ci',
];

const List<String> _boliviaDepartments = [
  'la paz',
  'cochabamba',
  'santa cruz',
  'oruro',
  'potosi',
  'chuquisaca',
  'tarija',
  'beni',
  'pando',
  'santa cruz de la sierra',
];

const Set<String> _boliviaDepartmentAbbreviations = {
  'lpz',
  'cbb',
  'cbba',
  'scz',
  'oru',
  'pts',
  'chq',
  'tja',
  'bni',
  'pnd',
};

const List<String> _departmentContextWords = [
  'departamento',
  'depto',
  'dpto',
  'ciudad',
  'provincia',
];
