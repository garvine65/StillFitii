package com.stillfiti.stillfiti_mobile

import org.json.JSONArray

/**
 * Decodes StringList values written by Flutter's SharedPreferences plugin.
 *
 * Android stores a Flutter string list as a JSON array prefixed with its
 * list-format marker, for example:
 * "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu![\"betika.com\"]".
 */
object FlutterPreferences {
    private const val STRING_LIST_PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!"

    fun decodeStringList(raw: String?): Set<String> {
        if (raw.isNullOrBlank()) return emptySet()

        return try {
            val json = if (raw.startsWith(STRING_LIST_PREFIX)) {
                raw.removePrefix(STRING_LIST_PREFIX)
            } else {
                raw
            }

            val values = JSONArray(json)
            buildSet {
                for (index in 0 until values.length()) {
                    add(values.getString(index))
                }
            }
        } catch (_: Exception) {
            emptySet()
        }
    }
}
