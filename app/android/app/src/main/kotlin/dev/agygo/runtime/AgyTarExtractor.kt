package dev.agygo.runtime

import android.system.Os
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.util.zip.GZIPInputStream

/** Minimal, dependency-free ustar/PAX/GNU reader for the bundled rootfs. */
class AgyTarExtractor(
    private val root: File,
    private val onCompressedBytes: (Long) -> Unit,
) {
    private val buffer = ByteArray(64 * 1024)
    private val directoryModes = mutableListOf<Pair<File, Int>>()
    private val rootPath = root.canonicalPath

    private class CountingInput(input: InputStream, private val callback: (Long) -> Unit) : FilterInputStream(input) {
        var count = 0L
        override fun read(): Int = super.read().also { if (it >= 0) advance(1) }
        override fun read(bytes: ByteArray, offset: Int, length: Int): Int {
            val read = super.read(bytes, offset, length)
            if (read > 0) advance(read.toLong())
            return read
        }
        private fun advance(count: Long) {
            this.count += count
            callback(this.count)
        }
    }

    fun extractGzip(raw: InputStream) {
        raw.use {
            val counting = CountingInput(it.buffered(64 * 1024), onCompressedBytes)
            GZIPInputStream(counting, 64 * 1024).buffered(64 * 1024).use(::readTar)
        }
        for ((directory, mode) in directoryModes.asReversed()) chmod(directory, mode)
    }

    private fun readTar(input: InputStream) {
        val header = ByteArray(512)
        var longName: String? = null
        var longLink: String? = null
        var paxPath: String? = null
        var paxLink: String? = null
        var paxSize: Long? = null
        while (readFully(input, header, 512, allowEof = true)) {
            if (header.all { it == 0.toByte() }) break
            verifyChecksum(header)
            val type = Char(header[156].toUByte().toInt())
            var size = paxSize ?: number(header, 124, 12)
            when (type) {
                'L' -> { longName = textEntry(input, size); continue }
                'K' -> { longLink = textEntry(input, size); continue }
                'x' -> {
                    val pax = parsePax(textEntry(input, size))
                    paxPath = pax["path"]
                    paxLink = pax["linkpath"]
                    paxSize = pax["size"]?.toLongOrNull()
                    continue
                }
                'g' -> { skip(input, padded(size)); continue }
            }
            val name = paxPath ?: longName ?: headerName(header)
            val link = paxLink ?: longLink ?: cString(header, 157, 100)
            val mode = (number(header, 100, 8).toInt() and 0xfff).let { if (it == 0) 0x1a4 else it }
            longName = null
            longLink = null
            paxPath = null
            paxLink = null
            paxSize = null
            val target = resolve(name)
            if (target == null) {
                skip(input, padded(size))
                continue
            }
            when (type) {
                '5' -> {
                    target.mkdirs()
                    directoryModes += target to mode
                }
                '2' -> {
                    require(link.isNotEmpty() && !link.contains('\u0000')) { "Invalid symlink in rootfs" }
                    target.parentFile?.mkdirs()
                    deleteExisting(target)
                    Os.symlink(link, target.absolutePath)
                }
                '1' -> {
                    val source = resolve(link)
                    target.parentFile?.mkdirs()
                    deleteExisting(target)
                    if (source?.isFile == true) {
                        FileInputStream(source).use { sourceInput ->
                            FileOutputStream(target).use { output -> sourceInput.copyTo(output, 64 * 1024) }
                        }
                        chmod(target, mode)
                    }
                }
                '0', '\u0000', '7' -> {
                    target.parentFile?.mkdirs()
                    deleteExisting(target)
                    FileOutputStream(target).use { output -> copyExactly(input, output, size) }
                    chmod(target, mode)
                    skip(input, padded(size) - size)
                    size = 0
                }
                else -> Unit // Device nodes and FIFOs are deliberately not created.
            }
            if (size > 0) skip(input, padded(size))
        }
    }

    private fun resolve(name: String): File? {
        val clean = name.trimStart('/').removePrefix("./").trimEnd('/')
        if (clean.isEmpty() || clean == ".") return null
        require(!clean.contains('\u0000')) { "NUL in archive path" }
        require(clean.split('/').none { it == ".." }) { "Archive path escapes rootfs: $name" }
        val target = File(root, clean)
        val parent = target.parentFile?.canonicalPath ?: return null
        require(parent == rootPath || parent.startsWith("$rootPath/")) { "Archive symlink escapes rootfs: $name" }
        return target
    }

    private fun deleteExisting(file: File) {
        val stat = try { Os.lstat(file.absolutePath) } catch (_: Exception) { null } ?: return
        if (android.system.OsConstants.S_ISDIR(stat.st_mode)) file.deleteRecursively() else file.delete()
    }

    private fun chmod(file: File, mode: Int) = runCatching { Os.chmod(file.absolutePath, mode) }.let { Unit }

    private fun copyExactly(input: InputStream, output: FileOutputStream, size: Long) {
        var remaining = size
        while (remaining > 0) {
            val wanted = minOf(buffer.size.toLong(), remaining).toInt()
            val read = input.read(buffer, 0, wanted)
            if (read < 0) throw IOException("Truncated tar file entry")
            output.write(buffer, 0, read)
            remaining -= read
        }
    }

    private fun textEntry(input: InputStream, size: Long): String {
        require(size in 0..1_048_576) { "Oversized tar metadata entry" }
        val bytes = ByteArray(size.toInt())
        require(readFully(input, bytes, bytes.size)) { "Truncated tar metadata" }
        skip(input, padded(size) - size)
        return String(bytes, Charsets.UTF_8).trimEnd('\u0000')
    }

    private fun parsePax(text: String): Map<String, String> {
        val result = mutableMapOf<String, String>()
        val bytes = text.toByteArray(Charsets.UTF_8)
        var offset = 0
        while (offset < bytes.size) {
            var space = offset
            while (space < bytes.size && bytes[space] != ' '.code.toByte()) space++
            val length = String(bytes, offset, space - offset, Charsets.US_ASCII).toIntOrNull() ?: break
            if (length <= 0 || offset + length > bytes.size) break
            val record = String(bytes, space + 1, offset + length - space - 2, Charsets.UTF_8)
            val equals = record.indexOf('=')
            if (equals > 0) result[record.substring(0, equals)] = record.substring(equals + 1)
            offset += length
        }
        return result
    }

    private fun headerName(header: ByteArray): String {
        val name = cString(header, 0, 100)
        val prefix = cString(header, 345, 155)
        return if (prefix.isEmpty()) name else "$prefix/$name"
    }

    private fun verifyChecksum(header: ByteArray) {
        val expected = number(header, 148, 8)
        var actual = 0L
        for (index in header.indices) {
            actual += if (index in 148..155) 32 else header[index].toUByte().toInt()
        }
        require(expected == actual) { "Tar header checksum mismatch" }
    }

    private fun number(header: ByteArray, offset: Int, length: Int): Long {
        if (header[offset].toInt() and 0x80 != 0) {
            var value = header[offset].toLong() and 0x7f
            for (index in offset + 1 until offset + length) value = (value shl 8) or (header[index].toLong() and 0xff)
            return value
        }
        val text = cString(header, offset, length).trim()
        return if (text.isEmpty()) 0 else text.toLong(8)
    }

    private fun cString(header: ByteArray, offset: Int, length: Int): String {
        var end = offset
        while (end < offset + length && header[end] != 0.toByte()) end++
        return String(header, offset, end - offset, Charsets.UTF_8)
    }

    private fun readFully(input: InputStream, bytes: ByteArray, length: Int, allowEof: Boolean = false): Boolean {
        var offset = 0
        while (offset < length) {
            val read = input.read(bytes, offset, length - offset)
            if (read < 0) {
                if (allowEof && offset == 0) return false
                throw IOException("Truncated tar archive")
            }
            offset += read
        }
        return true
    }

    private fun skip(input: InputStream, count: Long) {
        var remaining = count
        while (remaining > 0) {
            val read = input.read(buffer, 0, minOf(buffer.size.toLong(), remaining).toInt())
            if (read < 0) throw IOException("Truncated tar padding")
            remaining -= read
        }
    }

    private fun padded(size: Long) = (size + 511) / 512 * 512
}
