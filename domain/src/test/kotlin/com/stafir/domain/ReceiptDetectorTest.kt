package com.stafir.domain

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReceiptDetectorTest {
    @Test fun italianReceipt() {
        val text = """
            DOCUMENTO COMMERCIALE
            di vendita o prestazione
            2 x Carbonara 24,00
            1 x Acqua 2,50
            Coperto 4,00
            TOTALE EUR 40,50
            Pagamento contante 50,00
            Resto 9,50
        """.trimIndent()
        assertTrue(ReceiptDetector.isReceipt(text))
    }

    @Test fun englishReceipt() {
        assertTrue(ReceiptDetector.isReceipt("COFFEE 3.50\nMUFFIN 2.75\nSUBTOTAL 6.25\nTAX 0.50\nTOTAL 6.75"))
    }

    @Test fun ordinaryTextIsNot() {
        assertFalse(ReceiptDetector.isReceipt("Benvenuti al Museo Egizio. Orario 9-19. Ingresso dalla piazza."))
        assertFalse(ReceiptDetector.isReceipt("La mia attiva estate al mare, 2023"))
        assertFalse(ReceiptDetector.isReceipt(""))
    }
}
