package com.nayeemdev.ledgerfly

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/** Takes text shared or selected in another app and opens it in LedgerFly's own task. */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT) ?: intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
        if (text != null) {
            val link = Uri.parse("ledgerfly://app/capture").buildUpon()
                .appendQueryParameter("text", text.take(MAX_LENGTH).toString())
                .build()
            startActivity(
                Intent(Intent.ACTION_VIEW, link, this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            )
        }
        finish()
    }

    private companion object {
        const val MAX_LENGTH = 2000
    }
}
