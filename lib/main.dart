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
  String? _result;
  String? _error;

  Future<void> _pickAndScan() async {
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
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
      setState(() {
        _result = (lines ?? []).join('\n');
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
              Text(_error!, style: const TextStyle(color: Colors.red)),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(
                  _result ?? 'No scan yet.',
                  style: const TextStyle(fontFamily: 'Menlo', fontSize: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
