import 'dart:io';

import '../js_runtime.dart';
import 'process_js_runtime.dart';
export 'flutter_js_runtime.dart' show FlutterJsRuntime;

JsRuntime createFlutterJsRuntime() {
  // Android / Windows 使用可终止的独立子进程隔离 JS。
  if (Platform.isAndroid || Platform.isWindows) return ProcessJsRuntime();
  // iOS / macOS：使用进程内 FlutterJsRuntime（flutter_js 基于 dart:ffi，
  // Apple 平台可用）。这样 JS 规则（含 browserFetch → WKWebView）在 iOS 可用。
  if (Platform.isIOS || Platform.isMacOS) return FlutterJsRuntime();
  throw UnsupportedError('当前平台尚未提供可用的 JS 引擎');
}
