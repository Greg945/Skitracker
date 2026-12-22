import SwiftUI
import WebKit

/// Offizieller YouTube-Player (IFrame-API) für einen Ausschnitt. Spielt ab `start` und pausiert bei `end`.
struct YouTubeClipPlayer: UIViewRepresentable {
    enum Phase: String, Equatable {
        case loading, playing, finished, offline, unavailable
    }

    let video: PisteVideo
    var replays: Int
    var onPhase: (Phase) -> Void

    /// YouTube verlangt von Apps einen Referrer aus der Bundle-ID, sonst Fehler 153.
    private static var origin: String { "https://\((Bundle.main.bundleIdentifier ?? "com.greg.skitracker").lowercased())" }

    func makeCoordinator() -> Coordinator { Coordinator(onPhase: onPhase) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        // Keine Cookies oder Verläufe auf dem iPhone behalten.
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "clip")
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        context.coordinator.replays = replays
        view.loadHTMLString(Self.html(for: video, origin: Self.origin), baseURL: URL(string: Self.origin))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onPhase = onPhase
        guard context.coordinator.replays != replays else { return }
        context.coordinator.replays = replays
        view.evaluateJavaScript("replay()")
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "clip")
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
    }

    /// Nur geprüfte Werte (`PisteVideo.isValid`) landen im Skript.
    static func html(for video: PisteVideo, origin: String) -> String {
        """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body,#p{margin:0;width:100%;height:100%;background:#000;overflow:hidden;border:0}</style>
        </head><body><div id="p"></div><script>
        // Das Ende prüft das Skript selbst: Der Parameter „end“ zeigt danach das Titelbild, und der Knopf von YouTube
        // startet dann das ganze Video. So bleibt das letzte Bild der Piste stehen, neues Abspielen beginnt bei START.
        const START=\(video.start), END=\(video.end.map(String.init) ?? "null");
        let player, done=false;
        const send=m=>window.webkit.messageHandlers.clip.postMessage(m);
        function onYouTubeIframeAPIReady(){
          player=new YT.Player('p',{width:'100%',height:'100%',videoId:'\(video.video)',
            playerVars:{autoplay:1,playsinline:1,rel:0,start:START,origin:'\(origin)',widget_referrer:'\(origin)'},
            events:{
              onReady:e=>e.target.playVideo(),
              onStateChange:e=>{
                if(e.data===1){if(done){done=false;player.seekTo(START,true)} send('playing')}
                if(e.data===0&&!done){done=true;send('finished')}
              },
              onError:()=>send('unavailable')}});
          setInterval(()=>{
            if(END&&player.getCurrentTime&&player.getPlayerState()===1&&player.getCurrentTime()>=END){
              player.pauseVideo(); if(!done){done=true;send('finished')}
            }},250);
        }
        function replay(){done=false;player.seekTo(START,true);player.playVideo()}
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="send('offline')"></script>
        </body></html>
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        var onPhase: (Phase) -> Void
        var replays = 0

        init(onPhase: @escaping (Phase) -> Void) { self.onPhase = onPhase }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let text = message.body as? String, let phase = Phase(rawValue: text) else { return }
            onPhase(phase)
        }

        /// Links aus dem Player (z. B. YouTube-Logo) außerhalb der App öffnen.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, url.scheme == "https" { UIApplication.shared.open(url) }
            return nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, action.targetFrame?.isMainFrame == true,
                  let url = action.request.url else { return .allow }
            _ = await UIApplication.shared.open(url)
            return .cancel
        }
    }
}
