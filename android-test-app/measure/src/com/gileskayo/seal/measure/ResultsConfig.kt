package com.gileskayo.seal.measure

/** Where "Send results" addresses its email. Nothing is ever sent without the tester pressing Send. */
object ResultsConfig {
    const val PLACEHOLDER = "RESULTS_EMAIL_TBD"

    /**
     * Where test results go: MARVIN's own mailbox, so MARVIN files them and can follow up with testers who haven't sent
     * any (owner, 2026-12-27). ONE place to set it. If it is ever set back to [PLACEHOLDER], the share sheet opens with
     * the "To" line empty and the tester types it.
     */
    const val RESULTS_EMAIL = "marvin@gileskayo.me"

    /** The mail sorter (MARVIN side, follow-up) files emails by this subject. */
    const val SUBJECT_PREFIX = "Seal Speak Android test results"

    fun isPlaceholder(address: String) = address.trim() == PLACEHOLDER

    private val plausible = Regex("^[^@\\s,;]+@[^@\\s,;]+\\.[^@\\s,;.]+$")

    fun recipients(address: String = RESULTS_EMAIL): Array<String> {
        val a = address.trim()
        return if (isPlaceholder(a) || !plausible.matches(a)) emptyArray() else arrayOf(a)
    }

    fun subject(model: String, conversations: Int) = "$SUBJECT_PREFIX (#341): $model, $conversations conversations"
}
