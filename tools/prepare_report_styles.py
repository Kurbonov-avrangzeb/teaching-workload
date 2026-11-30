"""Extract formatting and VBA without bundling sample records or source links."""
import argparse
import json
from copy import deepcopy
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from lxml import etree
from openpyxl import load_workbook

CONFIG = {
    'R1': ('Оригинал Тақ*.xlsx', '201', [1, 2, 3, 4, 5, 29], 6),
    'R2': ('*Сарбори.xlsx', 'Лист1', [1, 6, 9, 11, 12, 13, 14, 28], 19),
    'R3': ('*гурух*.xlsx', 'Лист1', [2, 3, 4, 5, 6, 7, 35], 5),
    'R4': ('*.xlsm', 'Омузгорон', [2, 4, 6, 7], 9),
}


def extract(root, output):
    output.mkdir(parents=True, exist_ok=True)
    for code, (pattern, name, rows, count) in CONFIG.items():
        path, = root.rglob(pattern)
        book = load_workbook(path)
        sheet = book[name]
        style_rows = {
            number: [sheet.cell(number, i).style_id for i in range(1, count + 1)]
            for number in rows
        }
        if code == 'R4':
            hidden = book['Данные']
            style_rows.update({
                106: [hidden.cell(6, col).style_id for col in range(1, 15)],
                107: [hidden.cell(7, col).style_id for col in range(1, 15)],
            })
        # Look up the original IDs without registering derived MergedCell styles.
        with ZipFile(path) as source:
            styles = etree.fromstring(source.read('xl/styles.xml'))
            xfs = styles.find('{*}cellXfs')
            for row in style_rows.values():
                for i, item in enumerate(row):
                    if item >= len(xfs):
                        original = book._cell_styles[item]
                        row[i] = next(
                            (idx for idx, candidate in enumerate(book._cell_styles[:len(xfs)])
                             if all(original[k] == candidate[k] for k in (0, 1, 3, 5, 6, 7, 8))),
                            0,
                        )
            fonts = styles.find('{*}fonts')
            sizes = {}
            wrapped = {}
            for item in {index for row in style_rows.values() for index in row} | {0}:
                style = xfs[item]
                size = fonts[int(style.get('fontId', '0'))].find('{*}sz')
                sizes[item] = float(size.get('val', '11')) if size is not None else 11
                alignment = style.find('{*}alignment')
                if alignment is not None and (
                    alignment.get('wrapText') == '1' or alignment.get('textRotation', '0') != '0'
                ):
                    continue
                copy = deepcopy(style)
                copy.set('applyAlignment', '1')
                alignment = copy.find('{*}alignment')
                if alignment is None:
                    alignment = etree.SubElement(copy, f'{{{etree.QName(copy).namespace}}}alignment')
                alignment.set('wrapText', '1')
                wrapped[item] = len(xfs)
                xfs.append(copy)
            xfs.set('count', str(len(xfs)))
            properties = {
                'rows': style_rows,
                'sizes': sizes,
                'wrapped': wrapped,
                'widths': [
                    next((dimension.width for dimension in sheet.column_dimensions.values()
                          if dimension.min <= col <= dimension.max), 12)
                    for col in range(1, count + 1)
                ],
                'paper': sheet.page_setup.paperSize or 9,
                'orientation': sheet.page_setup.orientation or 'portrait',
                'margins': {key: float(value) for key, value in sheet.page_margins},
            }
            with ZipFile(output / f'{code}.zip', 'w', ZIP_DEFLATED) as archive:
                archive.writestr('layout.json', json.dumps(properties))
                archive.writestr('xl/styles.xml', etree.tostring(styles, encoding='UTF-8', xml_declaration=True))
                archive.writestr('xl/theme/theme1.xml', source.read('xl/theme/theme1.xml'))
                if code == 'R4':
                    archive.writestr('xl/vbaProject.bin', source.read('xl/vbaProject.bin'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sources', type=Path)
    parser.add_argument('--out', type=Path, default=Path('assets/reports'))
    args = parser.parse_args()
    extract(args.sources, args.out)
