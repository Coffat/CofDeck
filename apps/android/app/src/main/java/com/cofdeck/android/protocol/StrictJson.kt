package com.cofdeck.android.protocol

/**
 * Pure-Kotlin strict RFC 8259 JSON parser and writer with depth and size bounds.
 * Avoids Android org.json runtime stubs in unit tests and enforces strict syntax.
 */
internal sealed interface JsonValue {
    data object Null : JsonValue
    data class Bool(val value: Boolean) : JsonValue
    data class Num(val raw: String, val doubleValue: Double) : JsonValue
    data class Str(val value: String) : JsonValue
    data class Arr(val items: List<JsonValue>) : JsonValue
    data class Obj(val entries: Map<String, JsonValue>) : JsonValue
}

internal class StrictJsonException(val code: String, message: String) : IllegalArgumentException(message)

internal object StrictJson {
    private const val MAX_DEPTH = 32

    fun parseObject(input: String, maxBytes: Int = 256 * 1024): JsonValue.Obj {
        if (input.toByteArray(Charsets.UTF_8).size > maxBytes) {
            throw StrictJsonException("message_too_large", "JSON payload exceeds $maxBytes bytes")
        }
        val parser = Parser(input)
        parser.skipWhitespace()
        val value = parser.parseValue(0)
        parser.skipWhitespace()
        if (!parser.isAtEnd()) {
            throw StrictJsonException("malformed_message", "Trailing characters after JSON root")
        }
        return value as? JsonValue.Obj
            ?: throw StrictJsonException("malformed_message", "JSON root must be an object")
    }

    fun stringify(value: Any?): String {
        val sb = StringBuilder()
        writeValue(sb, value)
        return sb.toString()
    }

    private fun writeValue(sb: StringBuilder, value: Any?) {
        when (value) {
            null, JsonValue.Null -> sb.append("null")
            is Boolean -> sb.append(if (value) "true" else "false")
            is JsonValue.Bool -> sb.append(if (value.value) "true" else "false")
            is Int, is Long -> sb.append(value.toString())
            is Double -> {
                require(value.isFinite()) { "Non-finite double cannot be serialized to JSON" }
                if (value % 1.0 == 0.0 && value >= Long.MIN_VALUE.toDouble() && value <= Long.MAX_VALUE.toDouble()) {
                    sb.append(value.toLong().toString())
                } else {
                    sb.append(value.toString())
                }
            }
            is JsonValue.Num -> sb.append(value.raw)
            is String -> writeString(sb, value)
            is JsonValue.Str -> writeString(sb, value.value)
            is Map<*, *> -> {
                sb.append('{')
                val entries = value.entries.sortedBy { it.key.toString() }
                entries.forEachIndexed { index, entry ->
                    if (index > 0) sb.append(',')
                    writeString(sb, entry.key.toString())
                    sb.append(':')
                    writeValue(sb, entry.value)
                }
                sb.append('}')
            }
            is JsonValue.Obj -> writeValue(sb, value.entries)
            is Iterable<*> -> {
                sb.append('[')
                var first = true
                for (item in value) {
                    if (!first) sb.append(',')
                    first = false
                    writeValue(sb, item)
                }
                sb.append(']')
            }
            is JsonValue.Arr -> writeValue(sb, value.items)
            else -> writeString(sb, value.toString())
        }
    }

    private fun writeString(sb: StringBuilder, s: String) {
        sb.append('"')
        for (ch in s) {
            when (ch) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\b' -> sb.append("\\b")
                '\u000C' -> sb.append("\\f")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> if (ch.code < 0x20) {
                    sb.append("\\u")
                    sb.append(ch.code.toString(16).padStart(4, '0'))
                } else {
                    sb.append(ch)
                }
            }
        }
        sb.append('"')
    }

    private class Parser(private val s: String) {
        private var pos = 0

        fun isAtEnd(): Boolean = pos >= s.length

        fun skipWhitespace() {
            while (pos < s.length) {
                when (s[pos]) {
                    ' ', '\t', '\r', '\n' -> pos++
                    else -> return
                }
            }
        }

        fun parseValue(depth: Int): JsonValue {
            if (depth > MAX_DEPTH) {
                throw StrictJsonException("malformed_message", "JSON nesting exceeds maximum depth")
            }
            skipWhitespace()
            if (isAtEnd()) throw StrictJsonException("malformed_message", "Unexpected end of JSON")
            return when (val ch = s[pos]) {
                '{' -> parseObject(depth)
                '[' -> parseArray(depth)
                '"' -> JsonValue.Str(parseString())
                't' -> {
                    expectLiteral("true")
                    JsonValue.Bool(true)
                }
                'f' -> {
                    expectLiteral("false")
                    JsonValue.Bool(false)
                }
                'n' -> {
                    expectLiteral("null")
                    JsonValue.Null
                }
                '-', in '0'..'9' -> parseNumber()
                else -> throw StrictJsonException("malformed_message", "Unexpected character '$ch' at $pos")
            }
        }

        private fun parseObject(depth: Int): JsonValue.Obj {
            pos++ // '{'
            skipWhitespace()
            val map = linkedMapOf<String, JsonValue>()
            if (!isAtEnd() && s[pos] == '}') {
                pos++
                return JsonValue.Obj(map)
            }
            while (true) {
                skipWhitespace()
                if (isAtEnd() || s[pos] != '"') {
                    throw StrictJsonException("malformed_message", "Expected string key at $pos")
                }
                val key = parseString()
                if (map.containsKey(key)) {
                    throw StrictJsonException("malformed_message", "Duplicate JSON key: $key")
                }
                skipWhitespace()
                if (isAtEnd() || s[pos] != ':') {
                    throw StrictJsonException("malformed_message", "Expected ':' after key at $pos")
                }
                pos++
                val value = parseValue(depth + 1)
                map[key] = value
                skipWhitespace()
                if (isAtEnd()) throw StrictJsonException("malformed_message", "Unterminated JSON object")
                when (s[pos]) {
                    ',' -> pos++
                    '}' -> {
                        pos++
                        return JsonValue.Obj(map)
                    }
                    else -> throw StrictJsonException("malformed_message", "Expected ',' or '}' at $pos")
                }
            }
        }

        private fun parseArray(depth: Int): JsonValue.Arr {
            pos++ // '['
            skipWhitespace()
            val list = mutableListOf<JsonValue>()
            if (!isAtEnd() && s[pos] == ']') {
                pos++
                return JsonValue.Arr(list)
            }
            while (true) {
                list.add(parseValue(depth + 1))
                skipWhitespace()
                if (isAtEnd()) throw StrictJsonException("malformed_message", "Unterminated JSON array")
                when (s[pos]) {
                    ',' -> pos++
                    ']' -> {
                        pos++
                        return JsonValue.Arr(list)
                    }
                    else -> throw StrictJsonException("malformed_message", "Expected ',' or ']' at $pos")
                }
            }
        }

        private fun parseString(): String {
            pos++ // opening '"'
            val sb = StringBuilder()
            while (pos < s.length) {
                val ch = s[pos++]
                when {
                    ch == '"' -> return sb.toString()
                    ch.code < 0x20 -> throw StrictJsonException("malformed_message", "Unescaped control char in string")
                    ch == '\\' -> {
                        if (pos >= s.length) throw StrictJsonException("malformed_message", "Unterminated escape")
                        when (val esc = s[pos++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > s.length) throw StrictJsonException("malformed_message", "Invalid unicode escape")
                                val hex = s.substring(pos, pos + 4)
                                val code = hex.toIntOrNull(16)
                                    ?: throw StrictJsonException("malformed_message", "Invalid unicode hex: $hex")
                                sb.append(code.toChar())
                                pos += 4
                            }
                            else -> throw StrictJsonException("malformed_message", "Invalid escape '\\$esc'")
                        }
                    }
                    else -> sb.append(ch)
                }
            }
            throw StrictJsonException("malformed_message", "Unterminated JSON string")
        }

        private fun parseNumber(): JsonValue.Num {
            val start = pos
            if (s[pos] == '-') pos++
            if (pos >= s.length) throw StrictJsonException("malformed_message", "Invalid JSON number")
            if (s[pos] == '0') {
                pos++
            } else if (s[pos] in '1'..'9') {
                while (pos < s.length && s[pos] in '0'..'9') pos++
            } else {
                throw StrictJsonException("malformed_message", "Invalid JSON number")
            }
            if (pos < s.length && s[pos] == '.') {
                pos++
                if (pos >= s.length || s[pos] !in '0'..'9') {
                    throw StrictJsonException("malformed_message", "Invalid fraction in JSON number")
                }
                while (pos < s.length && s[pos] in '0'..'9') pos++
            }
            if (pos < s.length && (s[pos] == 'e' || s[pos] == 'E')) {
                pos++
                if (pos < s.length && (s[pos] == '+' || s[pos] == '-')) pos++
                if (pos >= s.length || s[pos] !in '0'..'9') {
                    throw StrictJsonException("malformed_message", "Invalid exponent in JSON number")
                }
                while (pos < s.length && s[pos] in '0'..'9') pos++
            }
            val raw = s.substring(start, pos)
            val d = raw.toDoubleOrNull()
                ?: throw StrictJsonException("malformed_message", "Unparseable JSON number: $raw")
            if (!d.isFinite()) throw StrictJsonException("malformed_message", "Non-finite JSON number")
            return JsonValue.Num(raw, d)
        }

        private fun expectLiteral(literal: String) {
            if (!s.regionMatches(pos, literal, 0, literal.length)) {
                throw StrictJsonException("malformed_message", "Expected '$literal' at $pos")
            }
            pos += literal.length
        }
    }
}

internal fun JsonValue.Obj.requireNoUnknownKeys(allowed: Set<String>, errorCode: String) {
    if (entries.keys.any { it !in allowed }) {
        throw StrictJsonException(errorCode, "Unknown fields present")
    }
}

internal fun JsonValue.Obj.reqString(key: String): String {
    val v = entries[key] as? JsonValue.Str
        ?: throw StrictJsonException("invalid_field_format", "Missing or non-string field: $key")
    return v.value
}

internal fun JsonValue.Obj.optString(key: String): String? = when (val v = entries[key]) {
    null, JsonValue.Null -> null
    is JsonValue.Str -> v.value
    else -> throw StrictJsonException("invalid_field_format", "Field $key must be string or null")
}

internal fun JsonValue.Obj.reqInt(key: String): Int {
    val l = reqLong(key)
    if (l !in Int.MIN_VALUE..Int.MAX_VALUE) throw StrictJsonException("invalid_field_format", "Int overflow: $key")
    return l.toInt()
}

internal fun JsonValue.Obj.reqLong(key: String): Long {
    val v = entries[key] as? JsonValue.Num
        ?: throw StrictJsonException("invalid_field_format", "Missing or non-numeric field: $key")
    if (v.raw.contains('.') || v.raw.contains('e') || v.raw.contains('E')) {
        throw StrictJsonException("invalid_field_format", "Field $key must be an integer")
    }
    return v.raw.toLongOrNull()
        ?: throw StrictJsonException("invalid_field_format", "Integer out of range: $key")
}

internal fun JsonValue.Obj.optLong(key: String): Long? = when (val v = entries[key]) {
    null, JsonValue.Null -> null
    is JsonValue.Num -> {
        if (v.raw.contains('.') || v.raw.contains('e') || v.raw.contains('E')) {
            throw StrictJsonException("invalid_field_format", "Field $key must be an integer")
        }
        v.raw.toLongOrNull() ?: throw StrictJsonException("invalid_field_format", "Integer out of range: $key")
    }
    else -> throw StrictJsonException("invalid_field_format", "Field $key must be integer or null")
}

internal fun JsonValue.Obj.optDouble(key: String): Double? = when (val v = entries[key]) {
    null, JsonValue.Null -> null
    is JsonValue.Num -> v.doubleValue
    else -> throw StrictJsonException("invalid_field_format", "Field $key must be number or null")
}

internal fun JsonValue.Obj.optBool(key: String): Boolean? = when (val v = entries[key]) {
    null, JsonValue.Null -> null
    is JsonValue.Bool -> v.value
    else -> throw StrictJsonException("invalid_field_format", "Field $key must be boolean or null")
}

internal fun JsonValue.Obj.reqBool(key: String): Boolean {
    val v = entries[key] as? JsonValue.Bool
        ?: throw StrictJsonException("invalid_field_format", "Missing or non-boolean field: $key")
    return v.value
}

internal fun JsonValue.Obj.reqObj(key: String): JsonValue.Obj {
    return entries[key] as? JsonValue.Obj
        ?: throw StrictJsonException("invalid_field_format", "Missing or non-object field: $key")
}

internal fun JsonValue.Obj.reqArr(key: String): List<JsonValue> {
    val arr = entries[key] as? JsonValue.Arr
        ?: throw StrictJsonException("invalid_field_format", "Missing or non-array field: $key")
    return arr.items
}

internal fun JsonValue.Obj.optArr(key: String): List<JsonValue>? = when (val v = entries[key]) {
    null, JsonValue.Null -> null
    is JsonValue.Arr -> v.items
    else -> throw StrictJsonException("invalid_field_format", "Field $key must be array or null")
}
