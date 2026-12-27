package com.gileskayo.seal.measure

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ResultsConfigTest {
    @Test fun placeholderAddressIsNeverPutInTheEmail() {
        assertArrayEquals(emptyArray<String>(), ResultsConfig.recipients(ResultsConfig.PLACEHOLDER))
        assertTrue(ResultsConfig.isPlaceholder(ResultsConfig.PLACEHOLDER))
    }

    @Test fun aRealLookingAddressIsUsedTrimmed() {
        assertArrayEquals(arrayOf("tester@example.com"), ResultsConfig.recipients("  tester@example.com "))
    }

    @Test fun theConfiguredAddressIsMarvinsMailboxAndGoesInTheEmail() {
        assertArrayEquals(arrayOf("marvin@gileskayo.me"), ResultsConfig.recipients())
    }

    @Test fun garbageIsNotAnAddress() {
        for (bad in listOf("", " ", "no-at-sign", "a@b", "two@@example.com", "x@example.com, y@example.com", "a b@example.com"))
            assertArrayEquals(bad, emptyArray<String>(), ResultsConfig.recipients(bad))
    }

    @Test fun subjectNamesTheTicketAndModelForTheMailSorter() {
        val subject = ResultsConfig.subject("SM-A266B", 3)
        assertTrue(subject, subject.startsWith(ResultsConfig.SUBJECT_PREFIX))
        assertTrue(subject, subject.contains("SM-A266B") && subject.contains("3 conversations"))
    }
}
