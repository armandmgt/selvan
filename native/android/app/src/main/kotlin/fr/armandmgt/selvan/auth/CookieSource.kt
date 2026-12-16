package fr.armandmgt.selvan.auth

import android.webkit.CookieManager

/** The webview's cookie jar, behind an interface so JVM tests can fake it. */
interface CookieSource {
    /** The `Cookie` header value the webview would send to [url], if any. */
    fun cookieHeader(url: String): String?

    /** Drops every webview cookie, persisted ones included. */
    fun clear()
}

class WebViewCookieSource : CookieSource {
    override fun cookieHeader(url: String): String? =
        CookieManager.getInstance().getCookie(url)?.takeIf { it.isNotBlank() }

    override fun clear() {
        val manager = CookieManager.getInstance()
        manager.removeAllCookies(null)
        manager.flush()
    }
}
