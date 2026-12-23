package me.mitlist

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * The single entry point for every `mitlist://` link — the OAuth callback
 * (`mitlist:///auth/callback`), invites (`mitlist:///join/<code>`) and shared
 * recipes (`mitlist:///r/<token>`) — which it hands to [MainActivity].
 *
 * Exactly one activity may claim the scheme. Android ignores `pathPrefix` on
 * an intent filter that has no `host`, and these URIs have none (the triple
 * slash is deliberate: Flutter routes on the path), so splitting the scheme
 * across two activities by path does not work — both match every link, and
 * Android shows an app chooser listing "mitlist" twice for our own OAuth
 * redirect.
 *
 * The indirection also closes the Custom Tab that Google or Apple sign-in
 * runs in. The tab sits above MainActivity in this app's task, so a redirect
 * delivered straight to MainActivity (`singleTop`) would stack a *second*
 * Flutter activity on top of the tab and leave the browser in the back stack.
 * This activity gets a task of its own (`singleTask` with no affinity), so the
 * link is forwarded with `NEW_TASK`: that finds the task MainActivity already
 * runs in, `CLEAR_TOP` closes what is above it there — the tab included — and
 * `SINGLE_TOP` delivers the link to its `onNewIntent` for Flutter's router to
 * pick up. Without `NEW_TASK` every link and share into an open app started a
 * second MainActivity here: two apps on one database, the new one unable to
 * write. From a cold start MainActivity simply launches with the link as its
 * initial route.
 *
 * It also takes text shared from another app (`ACTION_SEND`, `text/plain`,
 * such as a link from the browser) and forwards it the same way, as
 * `mitlist:///share-target?text=…`, where the person picks where it goes.
 */
class DeepLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        forward(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        forward(intent)
    }

    private fun forward(source: Intent) {
        val link = if (source.action == Intent.ACTION_SEND) sharedTextLink(source) else source.data
        if (link != null) {
            startActivity(
                Intent(this, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    data = link
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP,
                    )
                },
            )
        }
        finish()
    }

    /** The share target's link for the text in a SEND intent, null without text. */
    private fun sharedTextLink(source: Intent): Uri? {
        val text = source.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim()
        if (text.isNullOrEmpty()) return null
        // Browsers share the page title as the subject and the address as the
        // text; the title names the recipe or the list.
        val subject = source.getStringExtra(Intent.EXTRA_SUBJECT)?.trim()
        val shared = if (subject.isNullOrEmpty() || text.contains(subject)) text else "$subject\n$text"
        return Uri.Builder()
            .scheme("mitlist")
            .authority("")
            .path("/share-target")
            .appendQueryParameter("text", shared.take(MAX_SHARED_TEXT))
            .build()
    }

    private companion object {
        /** Enough for a list or a link with its title; a shared article is cut. */
        const val MAX_SHARED_TEXT = 8000
    }
}
