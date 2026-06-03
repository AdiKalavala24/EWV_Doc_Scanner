import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';

void main() => runApp(const ScannerApp());

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Document Scanner',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: const ScannerHome(),
    );
  }
}

class ScannerHome extends StatefulWidget {
  const ScannerHome({super.key});

  @override
  State<ScannerHome> createState() => _ScannerHomeState();
}

class _ScannerHomeState extends State<ScannerHome> {
  static const _channel = MethodChannel('docscanner/vision');

  bool _busy = false;
  List<String> _rawLines = const [];
  List<K1Field> _fields = const [];
  String? _error;
  bool _scanned = false;

  Future<void> _pickAndScan() async {
    setState(() {
      _busy = true;
      _error = null;
      _fields = const [];
      _rawLines = const [];
      _scanned = false;
    });

    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'heic'],
      );
      if (picked == null || picked.files.single.path == null) {
        setState(() => _busy = false);
        return;
      }

      final path = picked.files.single.path!;
      final lines = await _channel.invokeMethod<List<dynamic>>(
        'scan',
        {'path': path},
      );

      final raw = (lines ?? []).map((e) => e.toString()).toList();
      setState(() {
        _rawLines = raw;
        _fields = K1Parser(raw).parse();
        _scanned = true;
        _busy = false;
      });
    } on PlatformException catch (e) {
      setState(() {
        _error = '${e.code}: ${e.message}';
        _busy = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Document Scanner')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _pickAndScan,
              icon: const Icon(Icons.document_scanner),
              label: Text(_busy ? 'Scanning…' : 'Pick PDF or image to scan'),
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            Expanded(child: _buildResult(context)),
          ],
        ),
      ),
    );
  }

  Widget _buildResult(BuildContext context) {
    if (!_scanned) {
      return const Center(child: Text('No scan yet.'));
    }
    if (_fields.isEmpty) {
      return const Center(child: Text('Scan complete, but no fields parsed.'));
    }

    String? currentSection;
    final children = <Widget>[];
    for (final f in _fields) {
      if (f.section != currentSection) {
        currentSection = f.section;
        children.add(_SectionHeader(currentSection!));
      }
      children.add(_FieldRow(f));
    }

    children.add(const SizedBox(height: 24));
    children.add(_RawSection(_rawLines));

    return ListView(children: children);
  }
}


class K1Field {
  final String section;
  final String label;
  final String? value; // null = not found in OCR text

  const K1Field(this.section, this.label, this.value);
}


// Parsing strategy:
//  normalize each line to lowercase alphanumeric for fuzzy keyword matching
//  for a numeric field, anchor on a keyword line and scan it + the next
//     few lines for the first plausible number token
//  distinctive tokens (EIN, masked SSN, percentages) are matched by
//     pattern over the whole blob, independent of label OCR quality

enum _Kind { number, percent, text, ein, ssn, checkbox }

class _Spec {
  final String section;
  final String label;
  final List<String> keys;
  final _Kind kind;
  final int window;
  const _Spec(
    this.section,
    this.label,
    this.keys,
    this.kind, {
    this.window = 2,
  });
}

class K1Parser {
  K1Parser(List<String> lines)
      : _lines = lines,
        _norm = lines.map(_alnum).toList(),
        _blob = lines.join('\n');

  final List<String> _lines;
  final List<String> _norm;
  final String _blob;

  static final _percentRe = RegExp(r'\d\.\d{4,6}');
  static final _einRe = RegExp(r'\b\d{2}-\d{7}\b');
  static final _ssnRe =
      RegExp(r'[\u2022\u00b7.*x]{3}[-\u2013][\u2022\u00b7.*x]{2}[-\u2013]\d{4}');
  // grouped thousands (27,942 / 27.942) OR plain integer/decimal, optional sign
  static final _numRe =
      RegExp(r'-?\(?\$?\s*\d{1,3}(?:[.,]\d{3})+\)?|-?\(?\$?\s*\d+(?:\.\d+)?\)?');

  static String _alnum(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static const List<_Spec> _specs = [
    // Part I — Partnership
    _Spec('Part I — Partnership', "A  Partnership's EIN", ['ein'], _Kind.ein),
    _Spec('Part I — Partnership', "B  Partnership's name", ['partnershipsname'],
        _Kind.text, window: 4),
    _Spec('Part I — Partnership', 'C  IRS center', ['irscenter'], _Kind.text),
    _Spec('Part I — Partnership', 'D  Publicly traded (PTP)', ['publiclytraded'],
        _Kind.checkbox),

    // Part II — Partner
    _Spec('Part II — Partner', "E  Partner's identifying number",
        ['identifying'], _Kind.ssn),
    _Spec('Part II — Partner', "F  Partner's name", ['partnersname'],
        _Kind.text, window: 4),
    _Spec('Part II — Partner', 'I1  Type of entity', ['typeofentity'],
        _Kind.text),
    _Spec('Part II — Partner', 'J  Profit (ending %)', ['profit'], _Kind.percent),
    _Spec('Part II — Partner', 'J  Loss (ending %)', ['loss'], _Kind.percent),
    _Spec('Part II — Partner', 'J  Capital (ending %)', ['capital'],
        _Kind.percent),
    _Spec('Part II — Partner', 'K  Nonrecourse (ending)', ['nonrecourse'],
        _Kind.number),
    _Spec('Part II — Partner', 'L  Beginning capital account',
        ['beginningcapitalaccount'], _Kind.number),
    _Spec('Part II — Partner', 'L  Capital contributed',
        ['capitalcontributed'], _Kind.number),
    _Spec('Part II — Partner', 'L  Current year increase (decrease)',
        ['currentyearincrease'], _Kind.number),
    _Spec('Part II — Partner', 'L  Withdrawals & distributions',
        ['withdrawals'], _Kind.number),
    _Spec('Part II — Partner', 'L  Ending capital account',
        ['endingcapitalaccount'], _Kind.number),

    _Spec('Part III — Income / Deductions / Credits',
        '1  Ordinary business income (loss)', ['ordinarybusinessincome'],
        _Kind.number),
    _Spec('Part III — Income / Deductions / Credits',
        '2  Net rental real estate income (loss)', ['netrentalrealestate'],
        _Kind.number),
    _Spec('Part III — Income / Deductions / Credits',
        '3  Other net rental income (loss)', ['othernetrental'], _Kind.number),
    _Spec('Part III — Income / Deductions / Credits', '4  Guaranteed payments',
        ['guaranteedpayments'], _Kind.number),
    _Spec('Part III — Income / Deductions / Credits', '5  Interest income',
        ['interestincome'], _Kind.number),
    _Spec('Part III — Income / Deductions / Credits', '6a  Ordinary dividends',
        ['ordinarydividends'], _Kind.number),
    _Spec('Part III — Income / Deductions / Credits',
        '9a  Net long-term capital gain (loss)', ['netlongtermcapital'],
        _Kind.number),
    _Spec('Part III — Income / Deductions / Credits',
        '10  Net section 1231 gain (loss)', ['netsection1231'], _Kind.number),
    _Spec('Part III — Income / Deductions / Credits', '13  Other deductions',
        ['otherdeductions'], _Kind.number),
    _Spec('Part III — Income / Deductions / Credits',
        '14  Self-employment earnings (loss)', ['selfemployment'],
        _Kind.number),
    _Spec('Part III — Income / Deductions / Credits', '15  Credits', ['credits'],
        _Kind.number),
    _Spec('Part III — Income / Deductions / Credits',
        '16  Foreign transactions', ['foreigntransactions'], _Kind.number),
    _Spec('Part III — Income / Deductions / Credits',
        '18  Tax-exempt income & nondeductible expenses', ['taxexemptincome'],
        _Kind.number),
    _Spec('Part III — Income / Deductions / Credits', '19  Distributions',
        ['distributions'], _Kind.number),
  ];

  List<K1Field> parse() {
    return _specs
        .map((s) => K1Field(s.section, s.label, _extract(s)))
        .toList(growable: false);
  }

  String? _extract(_Spec s) {
    switch (s.kind) {
      case _Kind.ein:
        return _einRe.firstMatch(_blob)?.group(0);
      case _Kind.ssn:
        return _ssnRe.firstMatch(_blob)?.group(0);
      case _Kind.checkbox:
        final i = _anchor(s.keys);
        if (i == null) return null;
        return _lines[i].toLowerCase().contains('x') ? 'Checked' : 'Not checked';
      case _Kind.percent:
        return _scanForward(s, _percentRe, suffix: '%');
      case _Kind.number:
        return _scanForward(s, _numRe, normalize: _normNumber);
      case _Kind.text:
        return _scanText(s);
    }
  }

  int? _anchor(List<String> keys) {
    for (var i = 0; i < _norm.length; i++) {
      for (final k in keys) {
        if (_norm[i].contains(k)) return i;
      }
    }
    return null;
  }

  String? _scanForward(
    _Spec s,
    RegExp re, {
    String suffix = '',
    String Function(String)? normalize,
  }) {
    final i = _anchor(s.keys);
    if (i == null) return null;
    final end = (i + s.window).clamp(0, _lines.length - 1);
    for (var j = i; j <= end; j++) {
      final m = re.firstMatch(_lines[j]);
      if (m != null) {
        final raw = m.group(0)!.trim();
        return (normalize?.call(raw) ?? raw) + suffix;
      }
    }
    return null;
  }

  String? _scanText(_Spec s) {
    final i = _anchor(s.keys);
    if (i == null) return null;
    // prefer trailing text on the anchor line, else the next non-empty line
    final tail = _lines[i].replaceAll(RegExp(r'.*[:)]'), '').trim();
    if (tail.isNotEmpty && tail.length > 2) return tail;
    final end = (i + s.window).clamp(0, _lines.length - 1);
    for (var j = i + 1; j <= end; j++) {
      final v = _lines[j].trim();
      if (v.isNotEmpty) return v;
    }
    return null;
  }

  static String _normNumber(String raw) {
    var negative = raw.contains('-') || raw.contains('(');
    var digits = raw.replaceAll(RegExp(r'[^\d.,]'), '');
    // if it looks like grouped thousands, drop separators
    final grouped = RegExp(r'^\d{1,3}([.,]\d{3})+$');
    if (grouped.hasMatch(digits)) {
      digits = digits.replaceAll(RegExp(r'[.,]'), '');
    }
    // re-group with commas for integer values
    if (!digits.contains('.')) {
      final n = int.tryParse(digits);
      if (n != null) {
        digits = n.toString().replaceAllMapped(
              RegExp(r'\B(?=(\d{3})+(?!\d))'),
              (m) => ',',
            );
      }
    }
    return negative ? '-$digits' : digits;
  }
}

// UI bits

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(
        title,
        style: Theme.of(context)
            .textTheme
            .titleSmall
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _FieldRow extends StatelessWidget {
  const _FieldRow(this.field);
  final K1Field field;

  @override
  Widget build(BuildContext context) {
    final missing = field.value == null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(field.label,
                style: const TextStyle(fontSize: 13, height: 1.3)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: Text(
              field.value ?? '—',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: 'Menlo',
                fontSize: 13,
                color: missing ? Colors.grey : null,
                fontWeight: missing ? FontWeight.normal : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RawSection extends StatelessWidget {
  const _RawSection(this.lines);
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Raw OCR text'),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: [
        SelectableText(
          lines.join('\n'),
          style: const TextStyle(fontFamily: 'Menlo', fontSize: 12),
        ),
      ],
    );
  }
}