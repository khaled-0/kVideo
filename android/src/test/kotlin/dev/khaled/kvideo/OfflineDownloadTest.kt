package dev.khaled.kvideo

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OfflineDownloadTest {
    @Test
    fun localUriIdentifiesTheDownloadWithoutChangingItsId() {
        val id = "Série 1/#2?cut=extended%"
        assertEquals(id, downloadIdFromUri(downloadUri(id)))
        assertNull(downloadIdFromUri("https://example.test/episode.m3u8"))
        assertNull(downloadIdFromUri("file:///episode.m3u8"))
    }

    @Test
    fun eachDownloadUsesItsOwnHeadersForTheSameUrl() {
        MockWebServer().use { server ->
            val url = server.url("/key").toString()
            repeat(2) { server.enqueue(MockResponse()) }
            downloadHttpClient(mapOf("Authorization" to "Bearer one")).get(url)
            downloadHttpClient(mapOf("Authorization" to "Bearer two")).get(url)
            assertEquals("Bearer one", server.takeRequest().getHeader("Authorization"))
            assertEquals("Bearer two", server.takeRequest().getHeader("Authorization"))
        }
    }

    @Test
    fun downloadHeadersReachRedirectTargetsAndLicenseServers() {
        MockWebServer().use { manifest ->
            MockWebServer().use { cdn ->
                val url = manifest.url("/playlist.m3u8").toString()
                val target = cdn.url("/segment").toString()
                manifest.enqueue(MockResponse().setResponseCode(302).setHeader("Location", target))
                cdn.enqueue(MockResponse())
                val headers = mapOf("X-Access-Token" to "secret", "Authorization" to "Bearer secret")
                val client = downloadHttpClient(headers)
                client.get(url)
                assertEquals("secret", manifest.takeRequest().getHeader("X-Access-Token"))
                val segment = cdn.takeRequest()
                assertEquals("Bearer secret", segment.getHeader("Authorization"))
                assertEquals("secret", segment.getHeader("X-Access-Token"))

                cdn.enqueue(MockResponse())
                client.get(cdn.url("/license").toString())
                assertEquals("Bearer secret", cdn.takeRequest().getHeader("Authorization"))
            }
        }
    }

    private fun OkHttpClient.get(url: String) {
        newCall(Request.Builder().url(url).build()).execute().use { assertEquals(200, it.code) }
    }
}
