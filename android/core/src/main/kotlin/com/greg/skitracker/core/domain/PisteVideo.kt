package com.greg.skitracker.core.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Video einer Pistenfahrt auf YouTube mit dem Ausschnitt, der nur diese Piste zeigt
 * (`<id>.videos.json`, Format siehe `docs/formats.md`). Es wird nichts heruntergeladen.
 */
@Serializable
data class PisteVideo(
    /** Pistennummer wie im Pistenplan, z. B. „14a“. */
    val ref: String,
    /** YouTube-ID. */
    val video: String,
    /** Ausschnitt in ganzen Sekunden. Ohne `end` läuft das Video bis zum Schluss. */
    val start: Int,
    val end: Int? = null,
    val coverage: Coverage,
    val title: String,
    val channel: String,
) {
    @Serializable
    enum class Coverage {
        /** Die ganze Piste von oben bis unten. */
        @SerialName("full") FULL,
        /** Nur ein Teil der Piste. */
        @SerialName("partial") PARTIAL,
    }

    /** Länge des Ausschnitts in Sekunden, null wenn er bis zum Schluss des Videos geht. */
    val duration: Double? get() = end?.let { (it - start).toDouble() }

    /** ID mit 11 erlaubten Zeichen und ein sinnvoller Ausschnitt. */
    val isValid: Boolean get() = ID.matches(video) && start >= 0 && (end ?: Int.MAX_VALUE) > start

    /** Öffnet das Video bei YouTube ab dem Start der Piste. */
    val watchURL: String get() = "https://www.youtube.com/watch?v=$video&t=${start}s"

    /**
     * Seite mit dem offiziellen YouTube-Player (IFrame-API). Spielt ab `start` und pausiert bei `end`; meldet
     * `loading`/`playing`/`finished`/`offline`/`unavailable` über `Clip.post(...)`. Nur für geprüfte Einträge
     * (`isValid`), damit nichts Fremdes ins Skript gelangt. Das Ende prüft das Skript selbst: Der Parameter „end“
     * zeigt danach das Titelbild, und der Knopf von YouTube startet dann das ganze Video. So bleibt das letzte Bild
     * der Piste stehen, neues Abspielen beginnt bei START.
     */
    fun playerHtml(origin: String): String {
        require(isValid)
        return """
            <!DOCTYPE html><html><head>
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <meta name="referrer" content="strict-origin-when-cross-origin">
            <style>html,body,#p{margin:0;width:100%;height:100%;background:#000;overflow:hidden;border:0}</style>
            </head><body><div id="p"></div><script>
            const START=$start, END=${end ?: "null"};
            let player, done=false;
            const send=m=>Clip.post(m);
            function onYouTubeIframeAPIReady(){
              player=new YT.Player('p',{width:'100%',height:'100%',videoId:'$video',
                playerVars:{autoplay:1,playsinline:1,rel:0,start:START,origin:'$origin',widget_referrer:'$origin'},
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
        """.trimIndent()
    }

    companion object {
        private val ID = Regex("[A-Za-z0-9_-]{11}")
    }
}

/** Inhalt von `<id>.videos.json`. */
@Serializable
data class PisteVideoCatalog(
    val format: Int,
    /** Tag, an dem alle Videos zuletzt geprüft wurden (JJJJ-MM-TT). */
    val checked: String,
    val videos: List<PisteVideo>,
) {
    /** Video zur Piste (`Piste.groupKey`), null wenn keines hinterlegt oder der Eintrag kaputt ist. */
    fun video(pisteGroup: String): PisteVideo? = videos.firstOrNull { "piste:${it.ref}" == pisteGroup && it.isValid }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }
        fun parse(text: String): PisteVideoCatalog = json.decodeFromString(serializer(), text)
    }
}
