// Externe Links (Nachrichten, Online-Chart) – ab 0.3.0.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/models.dart';
import '../core/news.dart';
import '../core/security.dart';
import '../core/store.dart';
import 'common.dart';

/// Öffnet eine Adresse im Standardbrowser – nur http/https (ab 0.7.1, Links aus fremden Feeds).
Future<void> openUrl(BuildContext context, String url) async {
  final uri = safeWebUri(url);
  var ok = false;
  if (uri != null) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!ok && context.mounted) toast(context, 'Konnte nicht öffnen: $url');
}

/// Ab 0.10.0: gespeicherte Datei (Bericht als PDF) mit dem Standardprogramm öffnen.
/// Unter Android geht das ohne Freigabe-Baustein nicht – dort wird angeboten, die Datei zu speichern.
Future<bool> openLocalFile(BuildContext context, String path) async {
  if (Platform.isAndroid || Platform.isIOS) return false;
  var ok = false;
  try {
    ok = await launchUrl(Uri.file(path), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) toast(context, 'Konnte nicht öffnen: $path');
  return ok;
}

bool get tradingViewEnabled => appStore.settings.tradingView != 'AUS';

/// Online-Chart einer Position: eingebettet (Android) oder im Browser.
Future<void> openTradingView(BuildContext context, Instrument inst) async {
  final sym = tradingViewSymbol(inst);
  if (sym.isEmpty) {
    toast(context, 'Kein Symbol für den Online-Chart – bitte in der Position eintragen.');
    return;
  }
  if (appStore.settings.tradingView == 'EINGEBETTET' && Platform.isAndroid) {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => TradingViewPage(title: inst.name, symbol: sym)));
    return;
  }
  await openUrl(context, tradingViewUrl(sym));
}

/// Kostenloses TradingView-Widget "Advanced Chart" in einer Webansicht (nur Android).
class TradingViewPage extends StatefulWidget {
  final String title, symbol;
  const TradingViewPage({super.key, required this.title, required this.symbol});
  @override
  State<TradingViewPage> createState() => _TradingViewPageState();
}

class _TradingViewPageState extends State<TradingViewPage> {
  WebViewController? _c;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (req) {
        // Links aus dem Widget (Hinweis des Anbieters) im Browser öffnen.
        if (req.url.startsWith('about:') || req.url.contains('tradingview-widget.com') ||
            req.url.contains('s3.tradingview.com') || req.url == 'https://www.tradingview.com/') {
          return NavigationDecision.navigate;
        }
        if (req.isMainFrame) {
          openUrl(context, req.url);
          return NavigationDecision.prevent;
        }
        return NavigationDecision.navigate;
      }))
      ..loadHtmlString(tradingViewWidgetHtml(widget.symbol, dark: dark), baseUrl: 'https://www.tradingview.com/');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('${widget.title} · ${widget.symbol}'),
          actions: [
            IconButton(
              tooltip: 'Im Browser öffnen',
              icon: const Icon(Icons.open_in_browser),
              onPressed: () => openUrl(context, tradingViewUrl(widget.symbol)),
            ),
          ],
        ),
        body: WebViewWidget(controller: _c!),
      );
}
