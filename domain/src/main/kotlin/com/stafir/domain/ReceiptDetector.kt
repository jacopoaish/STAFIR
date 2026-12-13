package com.stafir.domain

/**
 * Riconosce uno scontrino (o una ricevuta/fattura) dal testo letto nella foto:
 * parole tipiche ("totale", "IVA", "contanti"…) insieme a più prezzi (12,50).
 */
object ReceiptDetector {
    private val words = listOf(
        "totale", "subtotale", "iva", "piva", "scontrino", "documento commerciale", "contanti", "resto",
        "pagamento", "bancomat", "pagobancomat", "carta di credito", "importo", "euro", "eur", "cassa",
        "cassiere", "reparto", "sconto", "ricevuta", "fattura", "corrispettivo", "imponibile", "coperto",
        "total", "subtotal", "tax", "vat", "cash", "change", "receipt", "invoice", "amount", "tip",
    ).map { w -> Regex("(?<![a-z])" + w.split(" ").joinToString("\\s+") { Regex.escape(it) } + "(?![a-z])") }
    private val price = Regex("""(?<![\d.,])\d{1,5}[.,]\d{2}(?![\d])""")
    private val currency = Regex("""€|\beur\b|\$|£""")

    /** Quanto è probabile che sia uno scontrino (0 = per niente, 0.9 = quasi certo). */
    fun score(text: String): Float {
        val t = text.lowercase().replace("p.iva", "piva").replace("p. iva", "piva")
        val kw = words.count { it.containsMatchIn(t) }
        val prices = price.findAll(t).count()
        val money = currency.containsMatchIn(t)
        return when {
            kw >= 2 && prices >= 2 -> 0.9f
            kw >= 1 && prices >= 3 -> 0.75f
            money && prices >= 5 -> 0.6f
            else -> 0f
        }
    }

    fun isReceipt(text: String): Boolean = score(text) >= 0.6f
}
