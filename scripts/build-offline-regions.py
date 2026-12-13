"""Build from Natural Earth 5.1.1 Admin 1 (10m), using pyshp 2.3.1 and shapely 2.1.2."""
import hashlib
import json
import re
import sys
import zlib
from pathlib import Path

import shapefile
from shapely.geometry import shape
from shapely import make_valid

source = Path(sys.argv[1])
if hashlib.sha256(source.read_bytes()).hexdigest() != 'efc59726337323058f9446210adc96673179cd344e053666ee3d28cb58ba2b05':
    raise ValueError("Unexpected Natural Earth archive")
languages = ['en', 'zh', 'zht', 'ja', 'ko', 'es', 'pt']
parents = {
    'GB-EDH': ['Scotland', '苏格兰', '蘇格蘭', 'スコットランド', '스코틀랜드', 'Escocia', 'Escócia'],
    'GB-LND': ['England', '英格兰', '英格蘭', 'イングランド', '잉글랜드', 'Inglaterra', 'Inglaterra'],
    'FR-75': ['Île-de-France', '法兰西岛', '法蘭西島', 'イル＝ド＝フランス', '일드프랑스', 'Isla de Francia', 'Ilha de França']
}
london = ['London', '伦敦', '倫敦', 'ロンドン', '런던', 'Londres', 'Londres']

def polygons(geom):
    if geom.is_empty:
        return
    if geom.geom_type == 'Polygon':
        yield geom
    elif hasattr(geom, 'geoms'):
        for sub in geom.geoms:
            yield from polygons(sub)

def ring_points(ring):
    return [round(c * 100000) for xy in ring.coords for c in xy]

rows = []
for item in shapefile.Reader(str(source)).iterShapeRecords():
    r = item.record
    if not re.fullmatch('[A-Z]{2}', r.iso_a2) or not r.name:
        continue
    names = [r['name_' + lang] or r.name_en or r.name for lang in languages]
    code = r.iso_3166_2
    state, city, district = names, [], []
    if r.iso_a2 == 'GB' and (r.region == 'Greater London' or 'London Borough' in r.type_en or code == 'GB-LND'):
        state, city, district = parents['GB-LND'], london, names
    elif code in parents:
        state, city = parents[code], names
    elif r.type_en in ('City', 'Unitary District (city)', 'Independent city') or code in ('CN-SH','CN-BJ','CN-CQ','CN-TJ'):
        state, city = [], names
    parts = []
    # Leave a gap at borders and shorelines. Never expand a simplified polygon.
    base = make_valid(shape(item.shape.__geo_interface__))
    for original in polygons(base):
        if original.area < 0.0001:
            continue
        for poly in polygons(original.buffer(-0.0035, quad_segs=2).simplify(0.003)):
            if poly.area < 0.0001 or not original.covers(poly):
                continue
            rings = [ring_points(t) for t in [poly.exterior, *poly.interiors]]
            parts.append(dict(box=[round(c*100000) for c in poly.bounds], rings=rings))
    if parts:
        rows.append(dict(code=r.iso_a2, state=state, city=city, district=district, parts=parts))
out = Path(__file__).resolve().parents[1]/'Sources/PhotoTrail/OfflineRegions.bin'
text = ('[\n'+',\n'.join(json.dumps(r, ensure_ascii=False, separators=(',', ':')) for r in rows)+'\n]\n')
out.write_bytes(zlib.compress(text.encode(), 9)[2:-4])
print(len(rows),out.stat().st_size)
