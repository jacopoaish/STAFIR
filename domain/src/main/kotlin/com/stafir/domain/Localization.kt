package com.stafir.domain

/** Lingua dell'interfaccia: italiano o inglese (segue il telefono, oppure la scelta nelle Impostazioni). */
enum class Lang(val code: String) {
    IT("it"), EN("en");

    companion object {
        @Volatile
        var current: Lang = IT

        /** [choice] è la scelta salvata ("auto", "it", "en"); [systemLanguage] la lingua del telefono (es. "it", "en"). */
        fun detect(choice: String?, systemLanguage: String): Lang = when (choice) {
            "it" -> IT
            "en" -> EN
            else -> if (systemLanguage.lowercase().startsWith("it")) IT else EN
        }
    }
}

/** Traduce una scritta dell'interfaccia (la chiave è il testo italiano) e riempie i segnaposto %s. */
fun L(s: String, vararg args: Any?): String {
    var out = if (Lang.current == Lang.IT) s else Strings.en[s] ?: s
    for (a in args) {
        val i = out.indexOf("%s")
        if (i < 0) break
        out = out.substring(0, i) + a.toString() + out.substring(i + 2)
    }
    return out
}

/** Segna una scritta da tradurre più tardi con L(…): resta italiana qui, così non si fissa la lingua all'avvio. */
fun key(s: String): String = s
