import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../ui/design/design.dart';
import 'lc_sheets.dart';
import 'lc_text.dart';

/// In-app previews: web pages (HTML plugin), PDFs and images, inline with a
/// height you drag, or in a large window; each can also open outside.

/// Web pages show inside the app on Windows (WebView2).
bool get lcCanPreviewWeb => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Links in pages, sources and plugins open only as web or mail links:
/// never file:, \server\share, search-ms: or other handlers a shared
/// space or an AI-written page could use to run something on this PC.
Uri? lcWebUri(String url) {
  final text = url.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text.contains(':') ? text : 'https://$text');
  if (uri == null) return null;
  const safe = {'http', 'https', 'mailto'};
  if (!safe.contains(uri.scheme.toLowerCase())) return null;
  if (uri.scheme.toLowerCase() != 'mailto' && uri.host.isEmpty) return null;
  return uri;
}

/// Opens a web or mail link in the browser; false when it isn't one.
Future<bool> lcOpenWeb(String url) async {
  final uri = lcWebUri(url);
  if (uri == null) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
}

/// File types the PC may open with their default program: documents,
/// pictures, audio and video. Anything that could run (exe, bat, hta,
/// lnk, js, ps1…) is shown in its folder instead.
const lcOpenableTypes = {
  'pdf', 'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'svg', 'heic', 'tif', 'tiff', //
  'txt', 'md', 'csv', 'json', 'rtf', 'docx', 'xlsx', 'pptx', 'odt', 'ods', 'odp', 'epub',
  'mp3', 'm4a', 'wav', 'ogg', 'flac', 'aac', 'mp4', 'webm', 'mov', 'mkv', 'avi',
  'zip', 'html', 'htm',
};

bool lcCanOpenOutside(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 && lcOpenableTypes.contains(name.substring(dot + 1).toLowerCase());
}

/// Opens [path] with the PC's default program (browser for .html). Types
/// that could run code open their folder instead, with the file there.
Future<void> lcOpenOutside(BuildContext context, String path) async {
  final t = LcText.read(context);
  if (!lcCanOpenOutside(path)) {
    final cut = path.lastIndexOf(RegExp(r'[\\/]'));
    final folder = cut > 0 ? path.substring(0, cut) : path;
    await launchUrl(Uri.directory(folder)).catchError((_) => false);
    if (context.mounted) lcSay(context, t('This type of file can run programs, so its folder was opened instead'));
    return;
  }
  final ok = await launchUrl(Uri.file(path)).catchError((_) => false);
  if (!ok && context.mounted) lcSay(context, t('Could not open it outside the app'), error: true);
}

/// A box whose height you drag from its bottom edge (double-click: reset).
class LcResizable extends StatefulWidget {
  const LcResizable({super.key, required this.height, required this.onHeight, required this.child, this.min = 140, this.max = 1400, this.initial = 420});
  final double height, min, max, initial;
  final ValueChanged<double> onHeight;
  final Widget child;
  @override
  State<LcResizable> createState() => _LcResizableState();
}

class _LcResizableState extends State<LcResizable> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final h = (_drag ?? widget.height).clamp(widget.min, widget.max).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: h, child: widget.child),
        MouseRegion(
          cursor: SystemMouseCursors.resizeRow,
          child: Tooltip(
            message: LcText.of(context)('Drag to resize · double-click to reset'),
            waitDuration: const Duration(milliseconds: 600),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => setState(() => _drag = h),
              onVerticalDragUpdate: (d) => setState(() => _drag = ((_drag ?? h) + d.delta.dy).clamp(widget.min, widget.max).toDouble()),
              onVerticalDragEnd: (_) {
                final v = _drag;
                setState(() => _drag = null);
                if (v != null) widget.onHeight(v.roundToDouble());
              },
              onDoubleTap: () => widget.onHeight(widget.initial),
              child: SizedBox(
                height: 14,
                child: Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A web page from a file on this PC, inside the app. [version] changing
/// reloads it.
class LcWebPreview extends StatefulWidget {
  const LcWebPreview({super.key, required this.path, this.version = 0, this.zoom = 1});
  final String path;
  final int version;

  /// 1 = 100%.
  final double zoom;
  @override
  State<LcWebPreview> createState() => _LcWebPreviewState();
}

class _LcWebPreviewState extends State<LcWebPreview> {
  WebviewController? _web;
  String? _error;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    if (!lcCanPreviewWeb) {
      setState(() => _error = 'Previews in the app need Windows.');
      return;
    }
    try {
      if (await WebviewController.getWebViewVersion() == null) {
        throw StateError('Microsoft Edge WebView2 is not installed.');
      }
      final web = WebviewController();
      await web.initialize();
      if (!mounted) {
        unawaited(web.dispose());
        return;
      }
      _web = web;
      await web.setBackgroundColor(Colors.white);
      await web.loadUrl(Uri.file(widget.path).toString());
      if (widget.zoom != 1) await web.setZoomFactor(widget.zoom);
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void didUpdateWidget(LcWebPreview old) {
    super.didUpdateWidget(old);
    final web = _web;
    if (web == null || !_ready) return;
    if (old.zoom != widget.zoom) unawaited(web.setZoomFactor(widget.zoom));
    if (old.path != widget.path) {
      unawaited(web.loadUrl(Uri.file(widget.path).toString()));
    } else if (old.version != widget.version) {
      unawaited(web.reload());
    }
  }

  @override
  void dispose() {
    unawaited(_web?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    if (_error != null) {
      return ColoredBox(
        color: p.field,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(K.s18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t('Could not show it here: {e}', {'e': _error!}),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.mute),
                ),
                const SizedBox(height: K.s12),
                TextButton.icon(onPressed: () => lcOpenOutside(context, widget.path), icon: const Icon(Icons.open_in_browser_rounded, size: 18), label: Text(t('Open in browser'))),
              ],
            ),
          ),
        ),
      );
    }
    if (!_ready) {
      return ColoredBox(
        color: p.field,
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    return Webview(_web!);
  }
}

/// A PDF from this PC, scrollable and zoomable (Ctrl + wheel).
class LcPdfPreview extends StatelessWidget {
  const LcPdfPreview({super.key, required this.path});
  final String path;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ColoredBox(
      color: p.field,
      child: PdfViewer.file(
        path,
        params: PdfViewerParams(backgroundColor: p.field, textSelectionParams: const PdfTextSelectionParams()),
      ),
    );
  }
}

/// A large in-app window over the page: Esc or × closes, the size button
/// fills the whole window, and "open outside" hands it to the PC.
Future<void> lcPreviewWindow(
  BuildContext context, {
  required String title,
  required IconData icon,
  required WidgetBuilder builder,
  String? outsidePath,
  String outsideLabel = 'Open in default app',
  List<Widget> Function(BuildContext context)? actions,
}) {
  final palette = context.palette;
  final t = LcText.read(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withAlpha(170),
    transitionDuration: const Duration(milliseconds: 140),
    transitionBuilder: (context, a, _, child) => FadeTransition(opacity: a, child: child),
    pageBuilder: (context, _, _) => PaletteScope(
      palette: palette,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: _PreviewWindow(title: title, icon: icon, builder: builder, outsidePath: outsidePath, outsideLabel: t(outsideLabel), actions: actions),
      ),
    ),
  );
}

class _PreviewWindow extends StatefulWidget {
  const _PreviewWindow({required this.title, required this.icon, required this.builder, required this.outsideLabel, this.outsidePath, this.actions});
  final String title, outsideLabel;
  final IconData icon;
  final WidgetBuilder builder;
  final String? outsidePath;
  final List<Widget> Function(BuildContext context)? actions;
  @override
  State<_PreviewWindow> createState() => _PreviewWindowState();
}

class _PreviewWindowState extends State<_PreviewWindow> {
  bool _full = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    void close() => Navigator.of(context).pop();
    final size = MediaQuery.sizeOf(context);
    final margin = _full ? 0.0 : (size.width < 700 ? 12.0 : 40.0);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): close, const SingleActivator(LogicalKeyboardKey.f11): () => setState(() => _full = !_full)},
      child: Focus(
        autofocus: true,
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.all(margin),
          child: Material(
            color: p.surface,
            borderRadius: BorderRadius.circular(_full ? 0 : K.rTile),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(K.s14, K.s6, K.s6, K.s6),
                  child: Row(
                    children: [
                      Icon(widget.icon, size: 20, color: p.mute),
                      const SizedBox(width: K.s6),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
                        ),
                      ),
                      ...?widget.actions?.call(context),
                      if (widget.outsidePath != null)
                        TextButton.icon(onPressed: () => lcOpenOutside(context, widget.outsidePath!), icon: const Icon(LcIcons.externalLink, size: 18), label: Text(widget.outsideLabel)),
                      IconButton(
                        tooltip: _full ? t('Smaller  ·  F11') : t('Fill the window  ·  F11'),
                        icon: Icon(_full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: p.ink),
                        onPressed: () => setState(() => _full = !_full),
                      ),
                      IconButton(
                        tooltip: t('Close  ·  Esc'),
                        icon: Icon(LcIcons.close, color: p.ink),
                        onPressed: close,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.line),
                Expanded(child: Builder(builder: widget.builder)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How to add a PDF: 'preview' (shown in the page) or 'file' (a card that
/// opens it). Null when dismissed.
Future<String?> lcAskPdfView(BuildContext context) {
  final t = LcText.read(context);
  return lcSheet<String>(context, (context) {
    final p = context.palette;
    Widget option(String value, IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: K.s12),
      child: Soft(
        label: title,
        color: p.field,
        onTap: () => Navigator.of(context).pop(value),
        child: Row(
          children: [
            Icon(icon, color: p.gradients[1][1], size: 28),
            const SizedBox(width: K.s14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(text, style: TextStyle(color: p.mute, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyP): () => Navigator.of(context).pop('preview'), const SingleActivator(LogicalKeyboardKey.keyF): () => Navigator.of(context).pop('file')},
      child: Focus(
        autofocus: true,
        child: LcSheetFrame(
          icon: LcIcons.pdf,
          title: t('Add the PDF as…'),
          children: [
            option('preview', Icons.chrome_reader_mode_outlined, t('Preview  (P)'), t('Shown right in the page; drag its bottom edge to make it taller or shorter.')),
            option('file', LcIcons.file, t('File  (F)'), t('A compact card; click it to read the PDF in a large window.')),
          ],
        ),
      ),
    );
  });
}

/// A web page with a small zoom bar over its corner (−, %, +). Ctrl+wheel
/// inside the page zooms too.
class LcWebFrame extends StatefulWidget {
  const LcWebFrame({super.key, required this.path, this.version = 0, this.zoom = 1, this.onZoom});
  final String path;
  final int version;
  final double zoom;

  /// Keeps the zoom (the block saves it); null: only while open.
  final ValueChanged<double>? onZoom;
  @override
  State<LcWebFrame> createState() => _LcWebFrameState();
}

class _LcWebFrameState extends State<LcWebFrame> {
  late double _zoom = widget.zoom;

  void _set(double z) {
    final v = (z.clamp(.25, 4.0) * 100).roundToDouble() / 100;
    setState(() => _zoom = v);
    widget.onZoom?.call(v);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    Widget b(IconData icon, String tip, VoidCallback onTap) => IconButton(
      tooltip: tip,
      iconSize: 16,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      icon: Icon(icon, color: p.ink),
      onPressed: onTap,
    );
    return Stack(
      children: [
        Positioned.fill(
          child: LcWebPreview(path: widget.path, version: widget.version, zoom: _zoom),
        ),
        PositionedDirectional(
          end: 8,
          bottom: 8,
          child: Material(
            color: p.surface.withAlpha(235),
            elevation: 2,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  b(LcIcons.remove, t('Zoom out'), () => _set(_zoom - .1)),
                  InkWell(
                    onTap: () => _set(1),
                    child: Tooltip(
                      message: t('Back to 100%'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Text(
                          '${(_zoom * 100).round()}%',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.ink),
                        ),
                      ),
                    ),
                  ),
                  b(LcIcons.add, t('Zoom in'), () => _set(_zoom + .1)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
