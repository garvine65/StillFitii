package com.stillfiti.stillfiti_mobile

import android.util.Log
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.nio.ByteBuffer

/**
 * LAYER 2 — Website Blocking (Local VPN)
 *
 * DnsPacketFilter: Handles parsing raw IPv4 UDP DNS packets (Port 53),
 * evaluating the target hostname against the user's blocked domains list,
 * and returning a sinkhole (0.0.0.0) response for blocked domains,
 * or forwarding to upstream DNS (1.1.1.1) for allowed domains.
 */
class DnsPacketFilter {

    companion object {
        private const val TAG = "DnsPacketFilter"
        private const val UPSTREAM_DNS = "1.1.1.1"
        private const val DNS_PORT = 53
    }

    /**
     * Inspects a raw IP packet from the TUN interface.
     * Returns true if it was handled (sinkholed or forwarded), false otherwise.
     */
    fun processPacket(
        packetBuffer: ByteArray,
        packetLength: Int,
        blockedDomains: Set<String>,
        upstreamSocket: DatagramSocket?
    ): ByteArray? {
        if (packetLength < 28) return null // Must be at least IP (20) + UDP (8) bytes

        val buffer = ByteBuffer.wrap(packetBuffer, 0, packetLength)

        // Verify IPv4
        val versionAndIhl = buffer.get(0).toInt() and 0xFF
        val version = versionAndIhl shr 4
        if (version != 4) return null

        val ihl = (versionAndIhl and 0x0F) * 4
        val protocol = buffer.get(9).toInt() and 0xFF
        if (protocol != 17) return null // UDP protocol = 17

        val udpHeaderOffset = ihl
        val destPort = ((buffer.get(udpHeaderOffset + 2).toInt() and 0xFF) shl 8) or
                (buffer.get(udpHeaderOffset + 3).toInt() and 0xFF)

        if (destPort != DNS_PORT) return null

        val dnsHeaderOffset = udpHeaderOffset + 8
        if (packetLength < dnsHeaderOffset + 12) return null

        val domainName = parseDnsQuestion(packetBuffer, dnsHeaderOffset + 12, packetLength) ?: return null

        Log.d(TAG, "DNS Query for: $domainName")

        val isBlocked = isDomainBlocked(domainName, blockedDomains)

        return if (isBlocked) {
            Log.i(TAG, "🚫 Blocking DNS request for $domainName")
            buildSinkholeResponse(packetBuffer, packetLength, ihl, dnsHeaderOffset)
        } else {
            forwardDnsQuery(packetBuffer, packetLength, ihl, dnsHeaderOffset, upstreamSocket)
        }
    }

    /**
     * Checks if domain or any parent domain is in blocked set.
     * e.g. "www.instagram.com" matches "instagram.com"
     */
    private fun isDomainBlocked(domain: String, blockedDomains: Set<String>): Boolean {
        val cleanDomain = domain.lowercase().trimEnd('.')
        if (blockedDomains.contains(cleanDomain)) return true

        val parts = cleanDomain.split(".")
        for (i in 1 until parts.size - 1) {
            val parentDomain = parts.subList(i, parts.size).joinToString(".")
            if (blockedDomains.contains(parentDomain)) return true
        }
        return false
    }

    /**
     * Parses the QNAME field from a DNS Question section.
     */
    private fun parseDnsQuestion(buffer: ByteArray, startOffset: Int, maxLen: Int): String? {
        var offset = startOffset
        val domainParts = mutableListOf<String>()

        try {
            while (offset < maxLen) {
                val len = buffer[offset].toInt() and 0xFF
                if (len == 0) break
                if ((len and 0xC0) == 0xC0) break // Compression pointer not expected in question
                offset++
                if (offset + len > maxLen) return null

                val part = String(buffer, offset, len, Charsets.US_ASCII)
                domainParts.add(part)
                offset += len
            }
            return if (domainParts.isNotEmpty()) domainParts.joinToString(".") else null
        } catch (e: Exception) {
            return null
        }
    }

    /**
     * Constructs a synthetic DNS response returning 0.0.0.0 (Sinkhole).
     */
    private fun buildSinkholeResponse(
        reqPacket: ByteArray,
        reqLen: Int,
        ihl: Int,
        dnsOffset: Int
    ): ByteArray {
        // Swap IP src and dst
        val resp = reqPacket.copyOf(reqLen)
        for (i in 0 until 4) {
            val tmp = resp[12 + i]
            resp[12 + i] = resp[16 + i]
            resp[16 + i] = tmp
        }

        val udpOffset = ihl
        // Swap UDP src and dst ports
        val srcPort0 = resp[udpOffset]
        val srcPort1 = resp[udpOffset + 1]
        resp[udpOffset] = resp[udpOffset + 2]
        resp[udpOffset + 1] = resp[udpOffset + 3]
        resp[udpOffset + 2] = srcPort0
        resp[udpOffset + 3] = srcPort1

        // Modify DNS Header flags: Response (0x8180 = Standard response, No error)
        resp[dnsOffset + 2] = 0x81.toByte()
        resp[dnsOffset + 3] = 0x80.toByte()

        // Set Answer Count = 1 (ANCOUNT)
        resp[dnsOffset + 6] = 0x00.toByte()
        resp[dnsOffset + 7] = 0x01.toByte()

        // Append 16-byte A-record answer (0.0.0.0) at end of DNS payload
        val answerRecord = byteArrayOf(
            0xC0.toByte(), 0x0C.toByte(), // Name pointer to QNAME at 0x0C
            0x00.toByte(), 0x01.toByte(), // Type A
            0x00.toByte(), 0x01.toByte(), // Class IN
            0x00.toByte(), 0x00.toByte(), 0x00.toByte(), 0x3C.toByte(), // TTL = 60s
            0x00.toByte(), 0x04.toByte(), // Data length = 4 bytes
            0x00.toByte(), 0x00.toByte(), 0x00.toByte(), 0x00.toByte()  // IP 0.0.0.0
        )

        val fullResp = ByteArray(reqLen + answerRecord.size)
        System.arraycopy(resp, 0, fullResp, 0, reqLen)
        System.arraycopy(answerRecord, 0, fullResp, reqLen, answerRecord.size)

        // Update IP Total Length header
        val totalLen = fullResp.size
        fullResp[2] = ((totalLen shr 8) and 0xFF).toByte()
        fullResp[3] = (totalLen and 0xFF).toByte()

        // Update UDP Length header
        val udpLen = totalLen - ihl
        fullResp[udpOffset + 4] = ((udpLen shr 8) and 0xFF).toByte()
        fullResp[udpOffset + 5] = (udpLen and 0xFF).toByte()

        // Clear UDP Checksum (0x0000 = disabled for IPv4 UDP)
        fullResp[udpOffset + 6] = 0x00.toByte()
        fullResp[udpOffset + 7] = 0x00.toByte()

        // The total length changed, so the original IPv4 checksum is no longer valid.
        updateIpv4HeaderChecksum(fullResp, ihl)

        return fullResp
    }

    /**
     * Forwards allowed DNS query to upstream DNS (1.1.1.1:53) and returns response packet.
     */
    private fun forwardDnsQuery(
        reqPacket: ByteArray,
        reqLen: Int,
        ihl: Int,
        dnsOffset: Int,
        socket: DatagramSocket?
    ): ByteArray? {
        if (socket == null) return null
        return try {
            val dnsPayloadLen = reqLen - dnsOffset
            val dnsQuery = ByteArray(dnsPayloadLen)
            System.arraycopy(reqPacket, dnsOffset, dnsQuery, 0, dnsPayloadLen)

            val upstreamAddr = InetAddress.getByName(UPSTREAM_DNS)
            val sendPacket = DatagramPacket(dnsQuery, dnsPayloadLen, upstreamAddr, DNS_PORT)
            socket.send(sendPacket)

            val recvBuf = ByteArray(1500)
            val recvPacket = DatagramPacket(recvBuf, recvBuf.size)
            socket.soTimeout = 2000 // 2 second timeout
            socket.receive(recvPacket)

            // Construct response IP/UDP packet back to TUN
            buildIpUdpPacket(reqPacket, ihl, dnsOffset, recvPacket.data, recvPacket.length)
        } catch (e: Exception) {
            Log.w(TAG, "Upstream DNS query failed: ${e.message}")
            null
        }
    }

    private fun buildIpUdpPacket(
        reqPacket: ByteArray,
        ihl: Int,
        dnsOffset: Int,
        dnsResponse: ByteArray,
        dnsRespLen: Int
    ): ByteArray {
        val totalLen = ihl + 8 + dnsRespLen
        val resp = ByteArray(totalLen)

        // Copy IP header
        System.arraycopy(reqPacket, 0, resp, 0, ihl)

        // Swap IP src & dst
        for (i in 0 until 4) {
            resp[12 + i] = reqPacket[16 + i]
            resp[16 + i] = reqPacket[12 + i]
        }
        resp[2] = ((totalLen shr 8) and 0xFF).toByte()
        resp[3] = (totalLen and 0xFF).toByte()

        val udpOffset = ihl
        // Swap UDP ports
        resp[udpOffset] = reqPacket[udpOffset + 2]
        resp[udpOffset + 1] = reqPacket[udpOffset + 3]
        resp[udpOffset + 2] = reqPacket[udpOffset]
        resp[udpOffset + 3] = reqPacket[udpOffset + 1]

        val udpLen = 8 + dnsRespLen
        resp[udpOffset + 4] = ((udpLen shr 8) and 0xFF).toByte()
        resp[udpOffset + 5] = (udpLen and 0xFF).toByte()
        resp[udpOffset + 6] = 0x00.toByte()
        resp[udpOffset + 7] = 0x00.toByte()

        // Copy DNS response payload
        System.arraycopy(dnsResponse, 0, resp, dnsOffset, dnsRespLen)

        // The DNS response can be a different size from the request.
        updateIpv4HeaderChecksum(resp, ihl)

        return resp
    }

    /** Recomputes the IPv4 header checksum after changing header fields. */
    private fun updateIpv4HeaderChecksum(packet: ByteArray, ihl: Int) {
        packet[10] = 0
        packet[11] = 0

        var sum = 0
        for (offset in 0 until ihl step 2) {
            val word = ((packet[offset].toInt() and 0xFF) shl 8) or
                    (packet[offset + 1].toInt() and 0xFF)
            sum += word
            while ((sum ushr 16) != 0) {
                sum = (sum and 0xFFFF) + (sum ushr 16)
            }
        }

        val checksum = sum.inv() and 0xFFFF
        packet[10] = (checksum ushr 8).toByte()
        packet[11] = checksum.toByte()
    }
}
