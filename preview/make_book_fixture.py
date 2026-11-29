#!/usr/bin/env python3
"""Deterministic DEFLATE vectors and a small FAT32 book-test image.

Usage: python3 preview/make_book_fixture.py OUTPUT_DIRECTORY
Only the Python standard library is needed. This is a parser fixture, with
only the FAT fields sxos uses; it is not intended for mounting by the host.
"""
import io
import pathlib
import struct
import sys
import zipfile
import zlib

out = pathlib.Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
payload = ("Alpha βeta. The quick brown fox jumps over the lazy dog.\n" * 400).encode()
(out / "plain.bin").write_bytes(payload)
for name, level, strategy, block in [
    ("stored", 0, zlib.Z_DEFAULT_STRATEGY, 0),
    ("fixed", 6, zlib.Z_FIXED, 1),
    ("dynamic", 6, zlib.Z_DEFAULT_STRATEGY, 2),
]:
    encoder = zlib.compressobj(level, zlib.DEFLATED, -15, strategy=strategy)
    packed = encoder.compress(payload) + encoder.flush()
    assert (packed[0] >> 1) & 3 == block
    assert zlib.decompress(packed, -15) == payload
    (out / f"{name}.def").write_bytes(packed)
(out / "empty.def").write_bytes(b"\x03\x00")

container = '<container><rootfiles><rootfile full-path="OPS/content.opf"/></rootfiles></container>'
opf = '''<package><metadata><dc:language>en</dc:language></metadata><manifest>
<item id="one" href="one.xhtml" media-type="application/xhtml+xml"/>
<item id="two" href="two.xhtml" media-type="application/xhtml+xml"/>
<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
</manifest><spine><itemref idref="one"/><itemref idref="two"/></spine></package>'''
nav = '''<html><body><nav epub:type="toc"><ol>
<li><a href="one.xhtml#start">First</a></li><li><a href="two.xhtml">Second</a></li>
</ol></nav></body></html>'''
chapter_one = '<html><body><p id="start">Alpha βeta</p></body></html>'
chapter_two = '<html><body><p>' + ('0123456789 ' * 200) + '</p></body></html>'


def epub(method):
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, 'w', compression=method) as archive:
        for path, text in [('META-INF/container.xml', container), ('OPS/content.opf', opf),
                           ('OPS/one.xhtml', chapter_one), ('OPS/two.xhtml', chapter_two),
                           ('OPS/nav.xhtml', nav)]:
            info = zipfile.ZipInfo(path, (2020, 1, 1, 0, 0, 0))
            info.compress_type = method
            archive.writestr(info, text.encode())
    return stream.getvalue()


def bad_crc(data):
    result = bytearray(data)
    pos = data.index(b'PK\x01\x02')
    while pos < len(data) and data[pos:pos + 4] == b'PK\x01\x02':
        n, x, c = struct.unpack_from('<HHH', data, pos + 28)
        name = data[pos + 46:pos + 46 + n]
        if name == b'OPS/one.xhtml':
            result[pos + 16] ^= 1
            return bytes(result)
        pos += 46 + n + x + c
    raise AssertionError('chapter not found')

stored = epub(zipfile.ZIP_STORED)
deflated = epub(zipfile.ZIP_DEFLATED)
files = [('stored.epub', stored), ('deflated.epub', deflated),
         ('badstore.epub', bad_crc(stored)), ('baddef.epub', bad_crc(deflated)),
         ('plain.txt', b'First line\r\n\r\nSecond line\r\n')]
def make_image(entries, path, extra_directories=()):
    # Preserve the original small-image layout and fault-test LBAs when only
    # Books is requested; application fixtures also carry synthetic fonts.
    directories = [('Books', entries), *extra_directories]
    assert len(directories) <= 15  # one root cluster, including terminator
    name_parts = lambda name: (len(name.encode('utf-16-le')) // 2 + 12) // 13
    def slots(dirname, files):
        children = sum(path.rpartition('/')[0] == dirname for path, _ in directories)
        return 1 + children + sum(name_parts(name) + 1 for name, _ in files)
    sizes = [(32 * slots(dirname, files) + 511) // 512 for dirname, files in directories]
    file_clusters = sum((len(data) + 511) // 512
                        for _, files in directories for _, data in files)
    clusters = max(118, 1 + sum(sizes) + file_clusters)
    fat_sectors = (clusters + 2 + 127) // 128
    data_start = 1 + fat_sectors
    sectors = data_start + clusters
    image = bytearray(sectors * 512)
    image[0] = 0xEB
    struct.pack_into('<H', image, 11, 512)
    image[13] = 1
    struct.pack_into('<H', image, 14, 1)
    image[16] = 1
    struct.pack_into('<III', image, 32, sectors, fat_sectors, 0)
    struct.pack_into('<I', image, 44, 2)
    image[510:512] = b'\x55\xaa'
    for i in range(clusters + 2):
        struct.pack_into('<I', image, 512 + 4 * i, 0x0FFFFFFF)
    def offset(cluster):
        return (data_start + cluster - 2) * 512
    cluster = 3 + sum(sizes)
    dir_cluster = 3
    lfn_offsets = [1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30]
    # Parents precede children. next_slot follows the last file or child
    # entry already written in each directory.
    next_slot = {'': offset(2)}
    for (dirname, dir_entries), dir_clusters in zip(directories, sizes):
        parent, _, short_name = dirname.rpartition('/')
        slot = next_slot[parent]
        assert len(short_name) <= 8
        image[slot:slot + 11] = short_name.upper().encode().ljust(11, b' ')
        image[slot + 11] = 0x10
        struct.pack_into('<H', image, slot + 26, dir_cluster)
        next_slot[parent] += 32
        for i in range(dir_clusters - 1):
            struct.pack_into('<I', image, 512 + 4 * (dir_cluster + i), dir_cluster + i + 1)
        dir_pos = offset(dir_cluster)
        for number, (name, data) in enumerate(dir_entries, 1):
            alias = f'F{number:07d}DAT'.encode()
            checksum = 0
            for c in alias:
                checksum = (((checksum & 1) << 7) | (checksum >> 1)) + c
                checksum &= 255
            raw = name.encode('utf-16-le')
            units = [raw[i] | raw[i + 1] << 8 for i in range(0, len(raw), 2)]
            parts = name_parts(name)
            for part in range(parts, 0, -1):
                image[dir_pos] = part | (64 if part == parts else 0)
                image[dir_pos + 11] = 15
                image[dir_pos + 13] = checksum
                for j, field in enumerate(lfn_offsets):
                    k = (part - 1) * 13 + j
                    value = units[k] if k < len(units) else (0 if k == len(units) else 65535)
                    struct.pack_into('<H', image, dir_pos + field, value)
                dir_pos += 32
            image[dir_pos:dir_pos + 11] = alias
            image[dir_pos + 11] = 0x20
            struct.pack_into('<H', image, dir_pos + 20, cluster >> 16)
            struct.pack_into('<H', image, dir_pos + 26, cluster & 65535)
            struct.pack_into('<I', image, dir_pos + 28, len(data))
            dir_pos += 32
            count = (len(data) + 511) // 512
            assert cluster + count <= clusters + 2 and dir_pos < offset(dir_cluster + dir_clusters)
            start = offset(cluster)
            image[start:start + len(data)] = data
            for i in range(count - 1):
                struct.pack_into('<I', image, 512 + 4 * (cluster + i), cluster + i + 1)
            cluster += count
        next_slot[dirname] = dir_pos
        dir_cluster += dir_clusters
    path.write_bytes(image)

make_image(files, out / 'books.img')

stream = io.BytesIO()
with zipfile.ZipFile(stream, 'w') as archive:
    for name, data, method in [
        ('stored-empty', b'', zipfile.ZIP_STORED),
        ('deflated-empty', b'', zipfile.ZIP_DEFLATED),
        ('bad-empty-crc', b'', zipfile.ZIP_STORED),
        ('bad-empty-stream', b'', zipfile.ZIP_DEFLATED),
        ('stored-mismatch', b'abc', zipfile.ZIP_STORED),
        ('too-big', b'abc', zipfile.ZIP_STORED),
        ('packed-too-big', b'abc', zipfile.ZIP_DEFLATED),
        ('unsupported', b'abc', zipfile.ZIP_STORED),
        ('bad-header', b'abc', zipfile.ZIP_STORED),
        ('bad-offset', b'abc', zipfile.ZIP_STORED),
        ('valid', bytes(range(256)) * 4, zipfile.ZIP_DEFLATED),
        ('valid-stored', bytes(range(256)) * 4, zipfile.ZIP_STORED),
        ('large-valid', bytes(range(256)) * 8192, zipfile.ZIP_DEFLATED),
        ('large-stored', bytes(range(256)) * 8192, zipfile.ZIP_STORED),
        ('short-member', b'abc', zipfile.ZIP_DEFLATED),
    ]:
        info = zipfile.ZipInfo(name, (2020, 1, 1, 0, 0, 0))
        info.compress_type = method
        archive.writestr(info, data)
edges = bytearray(stream.getvalue())
pos = edges.index(b'PK\x01\x02')
while edges[pos:pos + 4] == b'PK\x01\x02':
    n, x, c = struct.unpack_from('<HHH', edges, pos + 28)
    name = edges[pos + 46:pos + 46 + n].decode()
    local = struct.unpack_from('<I', edges, pos + 42)[0]
    if name == 'bad-empty-crc':
        edges[pos + 16] ^= 1
    elif name == 'bad-empty-stream':
        edges[local + 30 + n] = 7  # reserved DEFLATE block type
    elif name == 'stored-mismatch':
        struct.pack_into('<I', edges, pos + 20, 2)
    elif name == 'too-big':
        struct.pack_into('<I', edges, pos + 24, 0xFFFFFFFF)
    elif name == 'packed-too-big':
        struct.pack_into('<I', edges, pos + 20, 0xFFFFFFFF)
    elif name == 'unsupported':
        struct.pack_into('<H', edges, pos + 10, 99)
    elif name == 'bad-header':
        edges[local] = 0
    elif name == 'bad-offset':
        struct.pack_into('<I', edges, pos + 42, 0xFFFFFFFF)
    elif name == 'short-member':
        struct.pack_into('<I', edges, pos + 20, 10_000)
    pos += 46 + n + x + c
large_dir = b'\0' * (2 * 1024 * 1024 + 1)
eocd = struct.pack('<IHHHHIIH', 0x06054B50, 0, 0, 1, 1, len(large_dir), 0, 0)
max_eocd = struct.pack('<IHHHHIIH', 0x06054B50, 0, 0, 1, 1, len(large_dir) - 1, 0, 0)
make_image([('edges.zip', edges), ('large-dir.zip', large_dir + eocd),
            ('max-dir.zip', large_dir[:-1] + max_eocd),
            ('tiny.zip', b'PK'), ('not-zip.zip', b'X' * 100)], out / 'archive-edges.img')


def book_variant(package=opf, navigation=nav, extra=(), with_container=True,
                 first=chapter_one, second=chapter_two):
    stream = io.BytesIO()
    members = [('OPS/content.opf', package), ('OPS/one.xhtml', first),
               ('OPS/two.xhtml', second), ('OPS/nav.xhtml', navigation), *extra]
    if with_container:
        members.insert(0, ('META-INF/container.xml', container))
    with zipfile.ZipFile(stream, 'w') as archive:
        for name, data in members:
            info = zipfile.ZipInfo(name, (2020, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data.encode())
    return stream.getvalue()


ncx = '''<ncx><navMap><navPoint><navLabel><text></text></navLabel>
<content src="one.xhtml#start"/></navPoint><navPoint><navLabel><text>Second</text>
</navLabel><content src="two.xhtml"/></navPoint></navMap></ncx>'''
ncx_opf = opf.replace('</manifest>', '<item id="ncx" href="toc.ncx" '
                      'media-type="application/x-dtbncx+xml"/></manifest>')
nested_nav = '''<html><nav epub:type="toc"><ol><li><ol>
<li><a href="one.xhtml#start"><p>First</p><p>part</p></a><ol>
<li><a href="two.xhtml">Second</a></li></ol></li>
<li><a href="missing.xhtml">Skipped</a></li></ol></li></ol></nav></html>'''
long_text = b'\n\n'.join(bytes([65 + i % 26]) * 65536 for i in range(40))
make_image([
    ('long.txt', long_text), ('empty.txt', b''), ('spaces.txt', b' \r\n\t \n'),
    ('cp1252.txt', b'A\x80 B\x93 C\x94'),
    ('missing.epub', book_variant(with_container=False)),
    ('no-spine.epub', book_variant(package=opf.replace(
        '<itemref idref="one"/><itemref idref="two"/>', ''))),
    ('fallback.epub', book_variant(navigation='')),
    ('unknown.epub', book_variant(navigation='<nav><a href="absent">X</a></nav>')),
    ('ncx.epub', book_variant(package=ncx_opf, navigation='', extra=[('OPS/toc.ncx', ncx)])),
    ('nested.epub', book_variant(navigation=nested_nav)),
    ('many.epub', book_variant(package=opf.replace(
        '<itemref idref="one"/><itemref idref="two"/>', '<itemref idref="one"/>' * 1234),
        navigation='')),
    ('longpath.epub', book_variant(package=opf.replace('href="one.xhtml"',
                                                        'href="' + 'x' * 2000 + '"'))),
    ('empty-first.epub', book_variant(first='<html><body></body></html>')),
    ('empty-last.epub', book_variant(first='<p>' + 'A ' * 8000 + '</p>',
                                    second='<html><body></body></html>')),
    ('all-empty.epub', book_variant(first='', second='')),
    ('longlang.epub', book_variant(package=opf.replace('>en<', '>' + 'en-' * 10000 + '<'))),
], out / 'book-states.img')


def rectangle_font(width, height, line_gap=0):
    """Small sfnt mapping printable ASCII to a rectangle, for app tests."""
    groups = list(range(32, 127))
    cmap_length = 12 + 16 + 12 * len(groups)
    data = bytearray(280 + cmap_length)
    def u16(at, value):
        struct.pack_into('>H', data, at, value & 65535)
    def u32(at, value):
        struct.pack_into('>I', data, at, value)
    u32(0, 0x00010000)
    u16(4, 7)
    for i, (tag, start, length) in enumerate([
            ('head', 128, 54), ('maxp', 184, 6), ('hhea', 192, 36),
            ('hmtx', 228, 4), ('loca', 232, 12), ('glyf', 244, 34),
            ('cmap', 280, cmap_length)]):
        p = 12 + i * 16
        data[p:p + 4] = tag.encode()
        u32(p + 8, start)
        u32(p + 12, length)
    for at, value in [(146, 256), (178, 1), (188, 2), (196, height), (200, line_gap),
                      (226, 1), (228, width + 4), (244, 1), (250, width),
                      (252, height), (254, 3), (264, width), (268, -width),
                      (274, height), (282, 1), (284, 3), (286, 10), (292, 12)]:
        u16(at, value)
    u32(240, 34)
    data[258:262] = b'\x01' * 4
    u32(288, 12)
    u32(296, 16 + 12 * len(groups))
    u32(304, len(groups))
    for i, code in enumerate(groups):
        struct.pack_into('>III', data, 308 + 12 * i, code, code, 1)
    return bytes(data)


app_fonts = [('Fixture-Regular.ttf', rectangle_font(110, 200)),
             ('FixtureWide-Regular.ttf', rectangle_font(160, 220))]
app_books = [('first.epub', stored), ('second.epub', deflated),
             ('notes.txt', b'A native application fixture.\n\n' * 300)]
make_image(app_books, out / 'application.img', [('Fonts', app_fonts)])
make_image([], out / 'application-empty.img', [('Fonts', app_fonts)])

# Same basename and size exercise the folder component of persisted keys.
folder_root = [('same.txt', b'Root book.'), ('spare.txt', b'Extra.')]
fiction = ('Books/FICTION', [('same.txt', b'Nest book.')])
make_image(folder_root, out / 'application-folders.img', [('Fonts', app_fonts), fiction])

# At 28 px this font puts the first folder arrow's centre below the screen
# while its top three rows are still visible.
tall_rows = [('Fixture-Regular.ttf', rectangle_font(110, 200, line_gap=13_330))]
make_image(folder_root, out / 'application-tall-rows.img', [('Fonts', tall_rows), fiction])

print(out)
