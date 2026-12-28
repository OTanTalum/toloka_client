package io.github.otantalum.toloka_client

import android.system.Os
import android.util.Base64
import java.io.File
import java.security.KeyStore

/**
 * OpenSSL усередині libtorrent шукає сертифікати в теці, якої на Android немає,
 * тож відкидає кожен трекер з https, і роздача лишається без учасників.
 * Записує системні сертифікати в [target] і вказує на нього OpenSSL.
 * Викликати до запуску сесії libtorrent.
 */
fun trustSystemCertificates(target: File) {
    val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
    // Сертифікатам, які додав користувач, застосунки типово не довіряють.
    val certificates = store.aliases().toList()
        .filter { it.startsWith("system:") }
        .mapNotNull(store::getCertificate)
    check(certificates.isNotEmpty()) { "The system has no certificates" }
    target.writeText(certificates.joinToString("") {
        "-----BEGIN CERTIFICATE-----\n${Base64.encodeToString(it.encoded, Base64.DEFAULT)}-----END CERTIFICATE-----\n"
    })
    Os.setenv("SSL_CERT_FILE", target.path, true)
}
