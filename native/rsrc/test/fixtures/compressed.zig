pub fn bytes(p: anytype) ![]const u8 {
    return p.join(&.{
        &[_]u8{
            // header
            'R', 'S', 'R', 'C', '\r', '\n', // magic
            0x00, 0x03, // format
            'L', 'V', 'I', 'N', // kind
            'L', 'B', 'V', 'W', // creator
            0x00, 0x00, 0x00, 0x44, // info offset: 68
            0x00, 0x00, 0x00, 0x58, // info size: 88
            0x00, 0x00, 0x00, 0x20, // data offset: 32
            0x00, 0x00, 0x00, 0x24, // data size: 36
            // data, offset 32: section STRG 0
            0x00, 0x00, 0x00, 0x20, // length: 32, the inflated length and the 28 bytes of the zlib stream
            0x00, 0x00, 0x00, 0x2d, // inflated length: 45
        },
        try p.deflate(&[_]u8{
            0x00, 0x00, 0x00, 0x29, // counted text: 41 bytes
        } ++ "inflated text inflated text inflated text".*),
        &[_]u8{
            // info, offset 68: copy of the header
            'R', 'S', 'R', 'C', '\r', '\n', // magic
            0x00, 0x03, // format
            'L', 'V', 'I', 'N', // kind
            'L', 'B', 'V', 'W', // creator
            0x00, 0x00, 0x00, 0x44, // info offset
            0x00, 0x00, 0x00, 0x58, // info size
            0x00, 0x00, 0x00, 0x20, // data offset
            0x00, 0x00, 0x00, 0x24, // data size
            0x00, 0x00, 0x00, 0x00, // reserved
            0x00, 0x00, 0x00, 0x00, // reserved
            0x00, 0x00, 0x00, 0x20, // reserved
            0x00, 0x00, 0x00, 0x34, // block list: info + 52
            0x00, 0x00, 0x00, 0x58, // name table: info + 88
            // block list, info + 52
            0x00, 0x00, 0x00, 0x00, // tags: 1, less one
            'S', 'T', 'R', 'G', 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, // tag, sections less one, descriptors at block list + 16
            // descriptor of STRG 0
            0x00, 0x00, 0x00, 0x00, // id
            0xff, 0xff, 0xff, 0xff, // name: none
            0x00, 0x00, 0x00, 0x00, // word 8
            0x00, 0x00, 0x00, 0x00, // section at data + 0
            0x00, 0x00, 0x00, 0x00, // word 16
            // name table, info + 88: empty
        },
    });
}
