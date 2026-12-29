# Encode the selected RGB pixels as a small, metadata-free PNG. Each byte
# stays numeric until printf; BusyBox awk strings cannot retain embedded NUL.
function bit_xor(a, b,   bit, result) {
    for (bit = 1; a || b; bit *= 2) {
        if (a % 2 != b % 2) result += bit
        a = int(a / 2); b = int(b / 2)
    }
    return result
}
function put(b) { png[++used] = b }
function big(n) {
    put(int(n / 16777216) % 256); put(int(n / 65536) % 256)
    put(int(n / 256) % 256); put(n % 256)
}
function begin_chunk(count, name,   i) {
    big(count)
    start = used + 1
    for (i = 1; i <= 4; i++) put(ord[substr(name, i, 1)])
}
function end_chunk(   crc, i, bit) {
    crc = 4294967295
    for (i = start; i <= used; i++) {
        crc = bit_xor(crc, png[i])
        for (bit = 0; bit < 8; bit++)
            crc = crc % 2 ? bit_xor(int(crc / 2), 3988292384) : int(crc / 2)
    }
    big(4294967295 - crc)
}
function sample(byte) {
    put(byte)
    sum1 = (sum1 + byte) % 65521
    sum2 = (sum2 + sum1) % 65521
}
function write_png(width, height,   n, i, x, y, at) {
    for (i = 65; i <= 90; i++) ord[sprintf("%c", i)] = i
    put(137); put(80); put(78); put(71); put(13); put(10); put(26); put(10)
    begin_chunk(13, "IHDR")
    big(width); big(height); put(8); put(2); put(0); put(0); put(0)
    end_chunk()
    n = (width * 3 + 1) * height
    begin_chunk(n + 11, "IDAT")
    put(120); put(1); put(1); put(n % 256); put(int(n / 256))
    put(255 - n % 256); put(255 - int(n / 256))
    sum1 = 1
    for (y = 0; y < height; y++) {
        sample(0)
        for (x = 0; x < width; x++) {
            at = 3 * (y * width + x)
            sample(rgb[at]); sample(rgb[at + 1]); sample(rgb[at + 2])
        }
    }
    big(65536 * sum2 + sum1)
    end_chunk()
    begin_chunk(0, "IEND")
    end_chunk()
    for (i = 1; i <= used; i++) printf "%c", png[i]
}
