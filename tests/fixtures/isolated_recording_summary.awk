# SPDX-License-Identifier: MIT
# Input is the decimal octet stream from the approved BusyBox od applet.
{
    for (i = 1; i <= NF; i++)
        octets[++size] = $i
}
END {
    count = octets[5] + 256 * octets[6]
    if (size != 6 + 6 * count || count == 0 ||
        octets[1] != 79 || octets[2] != 82 || octets[3] != 67 || octets[4] != 65)
        exit 16
    maximum = -1
    for (i = 7; i <= size; i += 6) {
        value = octets[i + 4] + 256 * octets[i + 5]
        if (value > maximum) {
            maximum = value
            frame = octets[i] + 256 * octets[i + 1] + 65536 * octets[i + 2] + 16777216 * octets[i + 3]
        }
    }
    printf "{\"count\":%d,\"frame\":%d,\"max_value\":%d}\n", count, frame, maximum
}
