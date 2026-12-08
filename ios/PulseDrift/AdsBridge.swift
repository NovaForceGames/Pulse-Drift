import WebKit

/// Only the two bundled gameplay documents may report placement state. No game
/// input, pause, music, scores, or rewards travel through this bridge.
@MainActor
final class AdsBridge: NSObject, WKScriptMessageHandler {
    static let name = "pulseDriftPlacements"
    private let allowedPaths: Set<String>
    private let service: AdsService

    init(gameDirectory: URL, service: AdsService) {
        allowedPaths = Set(["index.html", "carrier-strike/realistic.html"].map {
            gameDirectory.appendingPathComponent($0).standardizedFileURL.resolvingSymlinksInPath().path
        })
        self.service = service
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.name, message.frameInfo.isMainFrame,
              let url = message.frameInfo.request.url, url.isFileURL,
              allowedPaths.contains(url.standardizedFileURL.resolvingSymlinksInPath().path),
              let surface = message.body as? String,
              let placement = AdsService.Surface(rawValue: surface) else { return }
        service.enter(placement)
    }

    // Observe existing placement markers without modifying the Build 14 game code.
    static let script = #"""
    (() => {
      const sink = window.webkit?.messageHandlers?.pulseDriftPlacements;
      if (!sink || location.protocol !== 'file:') return;
      const carrier = location.pathname.endsWith('/carrier-strike/realistic.html');
      if (!carrier && !location.pathname.endsWith('/Game/index.html')) return;
      function install() {
        let previous;
        function report() {
          const mode = document.getElementById('app')?.dataset.mode;
          const panel = document.getElementById('csFinalPanel');
          const finished = document.body.classList.contains('cs-finale') && !!panel?.querySelector('button');
          const state = carrier ? (finished ? 'debrief' : 'active')
            : mode === 'menu' ? 'menu' : mode === 'over' ? 'debrief' : 'active';
          if (state !== previous) { previous = state; sink.postMessage(state); }
        }
        const observer = new MutationObserver(report);
        if (carrier) {
          observer.observe(document.body, {attributes:true, attributeFilter:['class']});
          const panel = document.getElementById('csFinalPanel');
          if (panel) observer.observe(panel, {childList:true, attributes:true, attributeFilter:['data-done']});
          else {
            const setup = new MutationObserver(() => {
              const found = document.getElementById('csFinalPanel');
              if (!found) return;
              setup.disconnect();
              observer.observe(found, {childList:true, attributes:true, attributeFilter:['data-done']});
              report();
            });
            setup.observe(document.body, {childList:true, subtree:true});
          }
        } else {
          const app = document.getElementById('app');
          if (app) observer.observe(app, {attributes:true, attributeFilter:['data-mode']});
        }
        report();
      }
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', install, {once:true});
      else install();
    })();
    """#
}
