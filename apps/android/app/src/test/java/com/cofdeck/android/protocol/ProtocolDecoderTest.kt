package com.cofdeck.android.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ProtocolDecoderTest {
    private val valid = """
        {
          "protocolVersion":"1.0",
          "schemaVersion":1,
          "messageId":"0d8d44ee-0e88-4fd2-b2b1-bb289879b804",
          "type":"action.request",
          "sentAt":"2026-11-28T00:00:00Z",
          "payload":{
            "requestId":"40405f3f-f2a5-497c-9e80-4ed1cb444289",
            "actionId":"app.open",
            "arguments":{"bundleID":"com.apple.finder"},
            "idempotencyKey":"6ee64570-ec7a-4798-a759-4d9008b306a7",
            "requestedAt":"2026-11-28T00:00:00Z"
          }
        }
    """.trimIndent()

    @Test
    fun decodesTypedActionRequest() {
        val result = ProtocolDecoder.decodeActionRequest(valid)
        assertTrue(result is ProtocolDecodeResult.Valid)
        assertEquals("app.open", (result as ProtocolDecodeResult.Valid).request.actionId)
    }

    @Test
    fun rejectsUnknownActionFieldsAtProtocolBoundary() {
        val input = valid.replace("\"actionId\":\"app.open\"", "\"actionId\":\"app.open\",\"shell\":\"echo unsafe\"")
        assertEquals(ProtocolDecodeResult.Invalid("unknown_action_field"), ProtocolDecoder.decodeActionRequest(input))
    }

    @Test
    fun rejectsUnrecognizedMessageType() {
        assertEquals(
            ProtocolDecodeResult.Invalid("unexpected_message_type"),
            ProtocolDecoder.decodeActionRequest(valid.replace("action.request", "shell.execute")),
        )
    }

    @Test
    fun rejectsControlCharactersInArguments() {
        val input = valid.replace("com.apple.finder", "com.apple.finder\\nunsafe")
        assertEquals(ProtocolDecodeResult.Invalid("invalid_argument_value"), ProtocolDecoder.decodeActionRequest(input))
    }
}
