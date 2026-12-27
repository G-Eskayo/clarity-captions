package com.gileskayo.seal.packs

import com.google.android.play.core.assetpacks.model.AssetPackErrorCode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Google Play's error codes, in the words the person sees. */
class PlayErrorsTest {
    @Test fun noNetworkIsOffline() =
        assertEquals(DownloadProblem.Offline, PlayPackSource.playError(AssetPackErrorCode.NETWORK_ERROR, 0).problem)

    @Test fun playOutOfRoomIsNoSpace() =
        assertEquals(DownloadProblem.NoSpace, PlayPackSource.playError(AssetPackErrorCode.INSUFFICIENT_STORAGE, 0).problem)

    @Test fun everythingElseIsTheGeneralFailureWithItsCodeForTheLog() {
        for (code in listOf(AssetPackErrorCode.APP_UNAVAILABLE, AssetPackErrorCode.PACK_UNAVAILABLE, AssetPackErrorCode.ACCESS_DENIED,
                AssetPackErrorCode.API_NOT_AVAILABLE, AssetPackErrorCode.INTERNAL_ERROR, -999)) {
            val e = PlayPackSource.playError(code, 0)
            assertEquals(DownloadProblem.Failed, e.problem)
            assertTrue(e.message!!.contains("$code"))
        }
    }
}
