import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_static/shelf_static.dart';
import 'package:webview_windows/webview_windows.dart';

class DocxViewer extends StatefulWidget {
  const DocxViewer({super.key});

  @override
  State<DocxViewer> createState() => _DocxViewerState();
}

class _DocxViewerState extends State<DocxViewer> {
  final _webviewController = WebviewController();
  HttpServer? _localServer;
  bool _isReady = false;

  @override
  void initState() {
    super.initState();
    _initAll();
  }

  /// מאתר את תיקיית onlyoffice_web:
  /// 1. ליד ה-exe (production)
  /// 2. ליד pubspec.yaml (dev / flutter run)
  String _findWebPath() {
    final candidates = [
      p.join(p.dirname(Platform.resolvedExecutable), 'onlyoffice_web'),
      p.join(Directory.current.path, 'onlyoffice_web'),
    ];
    return candidates.firstWhere(
      (c) => Directory(c).existsSync(),
      orElse: () => candidates.last,
    );
  }

  Handler _buildHandler(String webPath) {
    final staticHandler = createStaticHandler(
      webPath,
      defaultDocument: 'office.html',
    );

    return const Pipeline()
        // COOP/COEP — נדרש ל-SharedArrayBuffer (WASM)
        .addMiddleware((inner) => (req) async {
              final res = await inner(req);
              return res.change(headers: {
                'Cross-Origin-Opener-Policy': 'same-origin',
                'Cross-Origin-Embedder-Policy': 'require-corp',
                'Access-Control-Allow-Origin': '*',
                ...res.headers,
              });
            })
        // Gzip — מגיש .gz אם קיים (קבצי SDK גדולים)
        .addMiddleware((inner) => (req) async {
              if ((req.headers['accept-encoding'] ?? '').contains('gzip')) {
                final gzFile =
                    File('${p.join(webPath, req.url.path)}.gz');
                if (await gzFile.exists()) {
                  return Response.ok(
                    gzFile.openRead(),
                    headers: {
                      'Content-Encoding': 'gzip',
                      'Content-Type': _mimeType(p.extension(req.url.path)),
                      'Cache-Control': 'public, max-age=86400',
                    },
                  );
                }
              }
              return inner(req);
            })
        .addHandler(staticHandler);
  }

  String _mimeType(String ext) {
    const map = {
      '.js': 'application/javascript',
      '.mjs': 'application/javascript',
      '.css': 'text/css',
      '.json': 'application/json',
      '.html': 'text/html; charset=utf-8',
      '.wasm': 'application/wasm',
      '.svg': 'image/svg+xml',
      '.png': 'image/png',
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.ttf': 'font/ttf',
      '.woff': 'font/woff',
      '.woff2': 'font/woff2',
    };
    return map[ext.toLowerCase()] ?? 'application/octet-stream';
  }

  Future<void> _initAll() async {
    try {
      final webPath = _findWebPath();
      debugPrint('📂 onlyoffice_web: $webPath');

      _localServer = await shelf_io.serve(
        _buildHandler(webPath),
        '127.0.0.1',
        0,
      );

      final url = 'http://127.0.0.1:${_localServer!.port}/office.html';
      debugPrint('🌐 Opening: $url');

      await _webviewController.initialize();
      await _webviewController.loadUrl(url);

      if (mounted) setState(() => _isReady = true);
    } catch (e, st) {
      debugPrint('❌ DocxViewer error: $e\n$st');
    }
  }

  @override
  void dispose() {
    _localServer?.close();
    _webviewController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isReady) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return Webview(_webviewController);
  }
}