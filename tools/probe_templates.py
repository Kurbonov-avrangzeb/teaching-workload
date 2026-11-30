"""Test one controlled write per supplied template without changing its ZIP parts."""
import argparse
from pathlib import Path
import re
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET
from zipfile import ZipFile

from openpyxl import load_workbook


def patch_cell(xml, address, value, formula=None):
    pattern = rb'(<c\b[^>]*\br="' + address.encode() + rb'"[^>]*?)(?:/>|>.*?</c>)'
    content = (f'<f>{formula}</f>' if formula else '') + f'<v>{value}</v>'

    def replace(match):
        return re.sub(rb' t="[^"]*"', b'', match[1]) + b'>' + content.encode() + b'</c>'

    changed, count = re.subn(pattern, replace, xml, flags=re.S)
    if count != 1:
        raise ValueError(f'Expected one existing cell at {address}, got {count}')
    return changed


def probe(source, destination, part, sheet, cells):
    with ZipFile(source) as original, ZipFile(destination, 'w') as result:
        xml = original.read(part)
        for address, value, formula in cells:
            xml = patch_cell(xml, address, value, formula)
        for entry in original.infolist():
            result.writestr(entry, xml if entry.filename == part else original.read(entry))
    with ZipFile(source) as original, ZipFile(destination) as result:
        assert result.testzip() is None
        assert original.namelist() == result.namelist()
        for name in original.namelist():
            if name != part:
                assert original.read(name) == result.read(name), name
        before, after = (ET.fromstring(z.read(part)) for z in (original, result))
        for tree in (before, after):
            for address, _, _ in cells:
                cell = next(c for c in tree.iter() if c.tag.endswith('}c') and c.get('r') == address)
                cell.attrib.pop('t', None)
                cell[:] = []
        assert ET.tostring(before) == ET.tostring(after)
    values = load_workbook(destination, data_only=True)
    formulas = load_workbook(destination)
    for address, value, formula in cells:
        assert values[sheet][address].value == value
        assert formulas[sheet][address].value == ('=' + formula if formula else value)
    print(f'{source.name}: {sheet} {cells} verified')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sources', type=Path)
    args = parser.parse_args()
    with TemporaryDirectory() as temporary:
        for source in sorted(args.sources.rglob('*.xls*')):
            destination = Path(temporary) / source.name
            part = 'xl/worksheets/sheet1.xml'
            if source.suffix == '.xlsm':
                probe(source, destination, part, 'Омузгорон',
                      [('F7', 18, None), ('G7', 40, None), ('H7', 58, 'SUM(F7:G7)')])
            elif 'Сарбори' in source.name:
                probe(source, destination, part, 'Лист1',
                      [('E14', 18, None), ('L14', 40, None), ('S14', 58, 'K14+R14'),
                       ('K14', 18, 'SUM(E14:J14)'), ('R14', 40, 'SUM(L14:Q14)')])
            elif 'гурух' in source.name:
                probe(source, destination, part, 'Лист1', [('D7', 18, None), ('E7', 40, None)])
            else:
                probe(source, destination, part, '201',
                      [('C7', 1, None), ('D7', 2, None), ('D4', 20, None),
                       ('E7', 58, 'C7*C4+D7*D4')])


if __name__ == '__main__':
    main()
