package fr.armandmgt.selvan.features.activities

/** Hands a path (`/activities/12`) to Hotwire's navigator (ADR 0007). A native screen never builds the next screen. */
fun interface NativeRouter {
    fun route(path: String)
}
